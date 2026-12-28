# Home relevance and delivery timing

The [post-submission review](ci-and-pacing.md) covers the CI repairs, frame delays, Eva history changes and retained misses. Release still defaults to Atmosphere.

This follow-up is separate from the submitted 2.3.0 build. The [previous measurements](../eva-starters.md) include the failed 148.341 ms Eva repeat. Earlier failures at 121.851 and 132.481 ms remain part of the record.

## Phone-width review

All images below are reduced exports of synthetic simulator captures. The selected clock, upcoming work, seeded dates and scroll position can differ between launches. The spacing comparison starts after the empty cards were already removed. The original personal reference stays private.

| Earlier | Revised |
| --- | --- |
| <img width="285" src="home-morning-before.jpg" alt="Home at Morning before"> | <img width="285" src="home-morning.jpg" alt="Home at Morning after"> |
| <img width="285" src="home-night-before.jpg" alt="Home in light appearance at Night before"> | <img width="285" src="home-night.jpg" alt="Home in light appearance at Night after"> |
| <img width="285" src="home-dark-before.jpg" alt="Morning header in dark appearance before"> | <img width="285" src="home-dark.jpg" alt="Morning header in dark appearance after"> |
| <img width="285" src="closed-before.jpg" alt="Empty schedule spacing on a closed day before"> | <img width="285" src="closed.jpg" alt="Empty schedule spacing on a closed day after"> |
| <img width="285" src="task-before.jpg" alt="Task name prompt before"> | <img width="285" src="task.jpg" alt="Task name prompt after"> |
| <img width="285" src="journal-before.jpg" alt="Journal library before"> | <img width="285" src="journal.jpg" alt="Journal library after"> |
| <img width="285" src="care-before.jpg" alt="Empty medication list before"> | <img width="285" src="care.jpg" alt="Empty medication list after"> |
| <img width="285" src="plan-before.jpg" alt="An open day in Plan before"> | <img width="285" src="plan.jpg" alt="An open day in Plan after"> |

| Light | Dark |
| --- | --- |
| <img width="285" src="plan.jpg" alt="plan light"> | <img width="285" src="plan-dark.jpg" alt="plan dark"> |
| <img width="285" src="track-light.jpg" alt="track light"> | <img width="285" src="track-dark.jpg" alt="track dark"> |
| <img width="285" src="insights-light.jpg" alt="insights light"> | <img width="285" src="insights-dark.jpg" alt="insights dark"> |
| <img width="285" src="eva-light.jpg" alt="eva light"> | <img width="285" src="eva-dark.jpg" alt="eva dark"> |
| <img width="285" src="settings-eva-light.jpg" alt="settings-eva light"> | <img width="285" src="settings-eva-dark.jpg" alt="settings-eva dark"> |

| Other variants | Interaction checks |
| --- | --- |
| <img width="285" src="scheduled.jpg" alt="With timed work"> | <img width="285" src="guide.jpg" alt="Eva draft confirmation after guide dismissal"> |
| <img width="285" src="rtl.jpg" alt="Mirrored reading direction"> | <img width="285" src="ax.jpg" alt="Largest text size"> |
| <img width="285" src="opaque.jpg" alt="Reduce Transparency"> | <img width="285" src="closed.jpg" alt="Regular transparency"> |

<details>
<summary>Secondary screens and recovery states</summary>

| Earlier | Revised |
| --- | --- |
| <img width="285" src="workout-before.jpg" alt="Empty workouts before"> | <img width="285" src="workout.jpg" alt="Empty workouts revised"> |
| <img width="285" src="body-before.jpg" alt="First body measurement before"> | <img width="285" src="body.jpg" alt="First body measurement revised"> |
| <img width="285" src="healthInsight-before.jpg" alt="Unavailable activity history before"> | <img width="285" src="healthInsight.jpg" alt="Unavailable activity history revised"> |
| <img width="285" src="reflection-before.jpg" alt="Journal week without entries before"> | <img width="285" src="reflection.jpg" alt="Journal week without entries revised"> |
| <img width="285" src="backlog-before.jpg" alt="Plan task list before"> | <img width="285" src="backlog.jpg" alt="Plan task list revised"> |
| <img width="285" src="weeklyPlanner-before.jpg" alt="Weekly task prompt before"> | <img width="285" src="weeklyPlanner.jpg" alt="Weekly task prompt revised"> |
| <img width="285" src="weeklyReview-before.jpg" alt="Weekly Reset before"> | <img width="285" src="weeklyReview.jpg" alt="Weekly Reset revised"> |
| <img width="285" src="settings-lifeManagement-before.jpg" alt="Life management before"> | <img width="285" src="settings-lifeManagement.jpg" alt="Life management revised"> |
| <img width="285" src="settings-models-before.jpg" alt="Offline model availability before"> | <img width="285" src="settings-models.jpg" alt="Offline model availability revised"> |
| <img width="285" src="settings-recovery-before.jpg" alt="Recovery before"> | <img width="285" src="settings-recovery.jpg" alt="Recovery revised"> |
| <img width="285" src="settings-notices-before.jpg" alt="Acknowledgements before"> | <img width="285" src="settings-notices.jpg" alt="Acknowledgements revised"> |
| <img width="285" src="track-ax-before.jpg" alt="Track with a clipped composer hint"> | <img width="285" src="track-ax.jpg" alt="Track at the largest text size with Log fully visible"> |
| <img width="285" src="plan-ax-before.jpg" alt="Truncated date and capacity on Plan"> | <img width="285" src="plan-ax.jpg" alt="Date and capacity above the day controls"> |

</details>

## What stays on Home

| State | Expected behavior |
| --- | --- |
| Closed day | Keep the heading and rhythm together. Do not add a second completion card. |
| Untimed tasks | Keep the actual tasks in Today. Omit the entire Up next section when its list is empty. |
| Timed work | Keep events, blocks and scheduled tasks in time order. Stack each time and description at accessibility sizes. |
| Empty automatic queue | Omit from the placement section before layout. Keep its provider in the refresh set. |
| Empty pinned queue | Offer a compact action with the existing destination. The layout cache distinguishes it from the populated tile. |
| Unresolved provider, unavailable, degraded, private, or editing | Keep the original state and controls. An empty snapshot cannot veto an outstanding dose, a real task, a routine or a recovery habit. |
| Last task completed | Keep the receipt, undo, refresh failures and date selection. |
| First use | Keep a chosen first action up front. Put optional guidance below the work. Keep customization reachable on an empty dashboard. |

Each tile and gallery example uses native content over the window landscape. Personal media and functional symbols remain. The clipped glass uses a legibility wash and switches to a solid surface for Reduce Transparency and Increase Contrast. Existing feature illustrations outside the Home tiles remain available.

Guide selections capture the Eva thread, draft and command. The sheet hands the choice back once dismissal finishes. Changed state invalidates the choice. Existing draft confirmation, generation and consent gates still apply.

## Secondary states

- Plan shows one reading surface per Backlog group, keeps the rows lazy and preserves task menus, selection and drag targets. A search or filter that hides everything offers Clear filters. A truly empty queue retains the normal Backlog clear state. The weekly composer now resolves its placeholder against the field.
- Body keeps its current reading and manual log action. Empty Workouts, Sleep and Movement keep manual capture. The Health connection notice owns the connection action. Empty histories omit the heading. A failed history refresh can be retried while cached evidence stays visible.
- A Journal week without entries or saved reports keeps its week and summary context. New entry replaces the unusable export and selection actions. Saved versions, entries, takeaways and export state remain accessible. A blank journal no longer reports two zero counters.
- Weekly Reset and related Eva flows use the same paired fill and label as other primary actions. Settings presents the status of unavailable models in normal reading ink. Life management uses real headings, and the pinned label can move below the area name. Recovery groups text on a single quiet surface.

## Reading contrast

Small text now shares the normal text floor. Semantic UIKit and SwiftUI colors, the earlier clay aliases and the daypart colors all received the same review. The foundation test measures three text roles on seven surfaces for light, dark and both increased-contrast variants. The separate appearance matrix includes flat contexts, clay backgrounds and accents. Disabled actions retain their disabled state and use a legible label.

| Measurement | Earlier | Revised |
| --- | ---: | ---: |
| Tertiary on light recessed paper | 3.10:1 | 5.45:1 |
| Tertiary on dark selected controls | 4.18:1 | 5.37:1 |
| Home Morning title, dark | 3.04:1 | 7.00:1 |
| Home Morning date, dark | 2.97:1 | 6.68:1 |
| Home Morning title, light | 11.05:1 | 11.05:1 |
| Home Morning date, light | 12.05:1 | 12.05:1 |

The first two rows compare resolved sRGB tokens. The last four use [fixed bands](../../../../scripts/scene_art/check_header_contrast.py) from matched 393 × 852 point captures. The dark comparison uses D and G. The light comparison uses A and G. They compare solid strokes to median sky luminance. The sky changes with solar phase, weather and viewport. Local pixel estimates cannot establish a minimum for every glyph in motion.

The [screen review](readability.json) records approximate luminance ranges for recognized text regions on the simulator. Review the pixels before treating any flag as a defect. The deliberately dimmed background behind Chats is inactive. Text ignored by OCR, scroll positions, translations and interaction states still require direct checks.

The largest text size revealed a second cause of weak contrast. A card taller than the viewport remained partway through its entrance transition while the first rows were visible. The entrance retains lift and scale at full opacity. Long picker titles measure at their natural width and scroll if they cannot fit. Journal voice search and filters share the field surface so the sun cannot pass directly behind either control.

The review spans 171 captures and 2,579 detected regions, including retests. All 61 registered routes appear in light and dark. Across the latest captures for all 122 combinations, nine regions fell below 4.5. Seven belong to the inactive Eva view beneath Chats. The remaining two correspond to scenic details between labels in the empty folder and below the Movement card. These flags remain in the data. This test does not cover every transient state or prove VoiceOver usability.

| Detected region | Earlier estimate | Latest estimate |
| --- | ---: | ---: |
| Disabled Add task, dark | 1.84:1 | 7.92:1 |
| Disabled Add task, light | 2.15:1 | 5.45:1 |
| Weekly Reset Next, dark | 2.97:1 | 10.34:1 |
| Weekly Reset Details, dark | 4.39:1 | 12.42:1 |
| Connect Health, dark | 4.39:1 | 9.16:1 |

At the largest accessibility size, Track showed a clipped hint in the floating composer. Short destination-specific hints now fit the available width. The full prompt remains the accessibility label. The separate compact chrome interaction check verifies scrolling and opening capture. Spoken output on real hardware still needs a VoiceOver pass.

At accessibility sizes, Plan gives the date and working-hours action separate full-width lines. An adaptive grid places Previous day and Next day together with the other controls below. The capacity card also stacks its numeric and descriptive rows. The new test verifies that the date, capacity and Next day controls are hittable and vertically separate. It steps forward a day and returns to the original date.

### Repeating the screen audit

Run the [contrast review](../../../../scripts/scene_art/review_contrast.swift) on macOS with full-size synthetic fixture screenshots from the dedicated simulator. Use the unscaled originals, since resampling or JPEG compression changes the result. Save the report locally.

```bash
swiftc scripts/scene_art/review_contrast.swift -o "$OUT/review-contrast"
"$OUT/review-contrast" "$OUT"/G/matrix/*.png > "$OUT/contrast-regions.tsv"
awk -F '\t' '$3 < 4.5' "$OUT/contrast-regions.tsv"
```

The columns give the fixture filename, y coordinate in points and the approximate ratio between the 1st and 99th luminance percentiles within the detected region. Inspect the original at that height and compare the other appearance. The script assumes English text at 3×. It ignores the outer system bands and prints no recognized words. A high ratio may come from an adjacent icon, a gradient or another label in the region. A low ratio may come from antialiasing or inactive content. Pair this inspection with the semantic color tests, large-type captures and actual interaction checks.

### Effect validation

The rendered Home tests reported 54 instances of a SwiftUI shader argument mismatch even though their functional assertions passed. SwiftUI supplies the origin and extent of a bounding rectangle. The affected Metal functions expected only the extent. Eva ink, Journal media, Memories and the fasting ring now accept four components and use local coordinates. The [shader argument check](../../../../scripts/scene_art/test_verify_shaders.py) verifies the shape of the arguments. The scenic compute kernel and resolution policy were unchanged. The G build repeated the three UI tests with zero custom shader errors in the combined console log.

## What the longest gap measures

The [trial data](trials.json) use the main-thread observation of command completion on the simulator. In each 90-second run the interval from 6 through 89 seconds supplies 83 seconds of observations and 16 complete five-second windows. The final three seconds still contribute to the mean and maximum gap. Keep the 20 fps, 100 frames per window, 100 ms maximum including both edges, full detail and original dimensions together.

| Build | Route | Frames | Mean fps | Lowest count | Worst gap in ms |
| --- | --- | ---: | ---: | ---: | ---: |
| A preserved preview | Eva | 1,836 | 22.12 | 103 | **425.551** |
| A preserved preview | Home | 1,748 | 21.06 | **89** | **194.503** |
| B extra instrumentation | Eva | 1,843 | 22.20 | 110 | **130.380** |
| B extra instrumentation | Home | 1,844 | 22.22 | 111 | 73.991 |
| C2 common-mode timer | Eva | 1,845 | 22.23 | 111 | 63.915 |
| C2 common-mode timer | Home | 1,844 | 22.22 | 111 | 58.454 |

A contained two distinct failures. The Eva offers were 421.388 ms apart. Home had 92 replaced waiting poses, a peak drawable acquisition of 132.073 ms and a 126.832 ms callback-to-observation interval on the second endpoint of its largest gap. The worst acquisition occurred on a different frame.

On B the Eva timer arrived 87.341 ms late with two expirations. Offers were 130.249 ms apart. The callback-to-observation interval was 27 µs. That frame spent 4 µs holding the probe lock, 2 µs finishing the mailbox and 14 µs waiting for the main actor. The 148.341 ms failure from the earlier build had 96.903 ms between callback and observation. The two signatures call for separate investigation.

C2 replaces the idle main-queue source with one repeating main-run-loop timer in common modes at the same 45 ms period and 1 ms tolerance. The interactive display link, bounded worker, history, renderer identity checks, fallback, thermal policy and pixel budget are unchanged. A delayed wake samples the current pose once. The new timer reports elapsed periods estimated from its nominal deadline. The previous source reported its dispatch expiration count directly. The UI also changed between B and C2. These are observed trials on a shared machine. A passing pair cannot establish causality or eliminate intermittent stalls.

## Reading a trace

Use the frame pair rather than summing session maxima. Relative timestamps are in microseconds. The second endpoint includes a breakdown of overlapping intervals. A hardware event can precede callback entry. A boundary gap may have no pair. Later traces include the most recent run-loop sleep and wake, Home or Eva body evaluation, sky layout and layer transaction commit at timer delivery. Sleep and wake at actor entry are separate. These landmarks establish ordering only. In an independent profile use LIFEBOARD_SCENIC_PROFILE=1 and correlate the Scenic signposts with SwiftUI, Core Animation and main-thread stacks. Profiling and screen recording belong outside acceptance runs.

Real-device validation requires separate Home and Eva launches with a matching session and a 90-second drawable marker. Keep Atmosphere as the Release default. Follow the [hardware checklist](../validation.md).

## Second simulator sweep

The later D build passed seven of eight initial scenes. All 5,554 frames in 250 measured seconds were full detail and every complete five-second window had at least 111 completions. The unchanged gap limit rejected Home. An independent Eva repeat also failed.

| Scene | Mean fps | Maximum gap in ms | Result |
| --- | ---: | ---: | --- |
| Eva | 22.22 | 55.503 | Pass |
| Home | 22.22 | 101.198 | Fail |
| Eva history | 22.21 | 50.874 | Pass |
| Eva settings | 22.21 | 50.597 | Pass |
| Track | 22.21 | 54.880 | Pass |
| Plan | 22.21 | 63.245 | Pass |
| Insights | 22.21 | 97.420 | Pass |
| Care | 22.21 | 71.317 | Pass |
| Eva repeat | 22.22 | 106.261 | Fail |

On Home, delivery was 25.794 ms late and another 12.400 ms passed before the offer. The worker took 1.394 ms to start, drawable acquisition took 7.378 ms and the main actor waited 6.211 ms. The last observed Home body and sky layout both predated the measured window. The latest layer commit preceded the late wake. These landmarks cannot identify unrelated work running on the machine.

On the Eva repeat, offers were 44.747 ms apart, the timer was 0.476 ms late and the callback-to-observation interval was 0.114 ms. Encoding to callback took 68.710 ms including only 0.114 ms of GPU execution. Later Debug traces optionally report GPU end relative to the same clock. When Metal supplies a usable timestamp within the submission interval, subtract GPU duration to estimate time before execution and measure GPU end to callback separately. Missing data stays unknown. The new fields cannot retroactively explain a previous frame.

The separate D recordings showed movement at 5, 15, 19, 21 and 25 seconds. Both retained title registration. The Home open-water estimate at the 0.25 luma threshold was 22.6, 21.0, 21.4 and 21.6 updates per second. The Eva recording failed the 1% out-of-order timestamp limit. Preserve this failure separately from unrecorded measurements.

## Hardware observations

[Sanitized device results](device.json) contain only graphics measurements. Each launch has its own entry. Segment numbers are local to that launch. A short marker remains incomplete even when a later marker qualifies. The personal devices received an in-place Debug preview using the common-mode timer and Home changes, before the subsequent contrast and diagnostic revisions. No simulator fixtures, model requests or cloud changes were used.

| Workload | 90 s marker | Mean fps | Lowest count | Longest gap in ms | GPU p95 in ms | CPU % | Detail |
| --- | --- | ---: | ---: | ---: | ---: | ---: | --- |
| iPhone earlier Home | Yes | 22.22 | 110 | 83.234 | 18.065 | 9.02 | 1,109 reduced |
| iPhone earlier Eva | Yes | 22.22 | 111 | 66.603 | 2.361 | 4.95 | Full |
| iPhone updated Eva | Yes | 22.22 | 110 | 66.602 | 1.881 | 6.06 | 606 reduced |
| iPad Home 1 | Yes | 22.23 | 111 | 62.526 | 0.725 | 14.18 | Full |
| iPad Home 2 | Yes | 22.22 | 111 | 62.525 | 0.724 | 15.73 | Full |
| iPad Home 3 | Yes | 22.23 | 111 | 58.357 | 0.724 | 4.32 | Full |
| iPad Eva 1 | Yes | 22.71 | 111 | 87.535 | 2.526 | 9.57 | Full |
| iPad Eva 2 | Yes | 22.23 | 110 | 62.525 | 0.952 | 4.74 | Full |
| iPad Eva 3 | Yes | 22.23 | 111 | 58.357 | 0.974 | 4.97 | Full |

On iPhone the updated Home sessions ended early, including reduced detail and an interruption. The old interruption label covered both sustained pressure and a command failure. Later Debug builds distinguish these causes. The Home interval at the start of the Eva launch stopped at the 65-second marker. Eva recovered to 607 × 1316 during its run but still failed the detail requirement. The repeat was observed only through 21 seconds before the phone was returned. Other early attempts interrupted by locking or restoration produced no qualifying sample.

The wired 11-inch iPad Pro reported 520 × 1389 for its active scenic viewport. All six Night runs passed with drawable timestamps, nominal thermal state, normal power policy, zero replaced poses and no reduced frames. The second Home observation was a fresh launch that remained on Home while waiting to open Eva. It counts only for Home. The three Eva launches used the existing Debug initial destination option. These are process relaunches without controlled cache temperature. The variation in CPU use and the higher initial cadence on Eva warrant a matched profile. They do not qualify the phone, energy use, gesture responsiveness or local inference.

### Morning tablet retest on December 28

After rechecking the paired, unlocked 11-inch iPad Pro, its installed app process, the profiles and the signed hashes, the latest preview replaced the previous development build in place. The tested binary was the 2.3.0 (8) Debug preview from the Plan change at `797dad9`. The later Release archive uses different version metadata and no Debug override.

[Six independent launches](tablet-morning.json) alternated Home and Eva on the same wired iPad in light appearance. All six passed at 520 × 1389 with a 90-second marker and drawable timestamps. The six 83-second observation intervals contain 11,068 presentations over 498 seconds and 96 complete five-second windows. Thermal state was nominal. No run reported a replaced waiting pose or reduced detail.

| Launch | Frames | Mean fps | Lowest five seconds | Worst gap in ms | GPU p95 in ms | Process CPU % |
| --- | ---: | ---: | ---: | ---: | ---: | ---: |
| Home 1 | 1,845 | 22.23 | 110 | 62.526 | 0.769 | 5.20 |
| Eva 1 | 1,844 | 22.22 | 111 | 62.526 | 0.939 | 4.80 |
| Home 2 | 1,844 | 22.22 | 111 | 62.526 | 0.826 | 6.26 |
| Eva 2 | 1,845 | 22.23 | 111 | 62.526 | 0.954 | 5.36 |
| Home 3 | 1,845 | 22.23 | 111 | 62.526 | 0.839 | 6.38 |
| Eva 3 | 1,845 | 22.23 | 110 | 62.526 | 0.939 | 5.90 |

For Home 1 the [frame comparison](../validation.md#compare-successive-launches) gives 44.723 ms between offers, a 0.007 ms decrease in offer-to-callback duration and a 17.810 ms increase in presentation time relative to the callback. Together these yield the 62.526 ms peak. Across the six peak pairs this last change ranged from 17.444 to 18.488 ms. The corresponding offer-to-callback changes were all under 0.45 ms in magnitude. These pairs do not reproduce the old simulator stall. They do not justify changing the 45 ms clock or display quality.

The earlier Night and current Morning runs differ in phase and cache history. No controlled improvement in power or CPU is inferred. Each trial started a new process, without flushing caches. Separate cold and warm qualification, unplugged energy, device gestures, restoration under pressure and fixed local inference remain open. Keep Atmosphere as the Release default.

## Third simulator sweep

G includes the final Metal signature and the tall-card entrance change. The unrecorded sweep passed all eight scenes at 590 × 1278 with 5,554 completions in 250 measured seconds, zero replacements and zero reduced frames. Each of 44 complete five-second windows had at least 111 completions. The CPU figures are process time as a percentage of one core on this host. Simulator GPU execution is not a hardware cost estimate.

| Scene | Mean fps | Maximum gap in ms | GPU p95 in ms | CPU % |
| --- | ---: | ---: | ---: | ---: |
| Eva | 22.22 | 52.938 | 0.118 | 3.54 |
| Home | 22.22 | 56.654 | 0.138 | 3.75 |
| Eva history | 22.21 | 52.000 | 0.126 | 3.35 |
| Eva settings | 22.21 | 52.325 | 0.126 | 3.51 |
| Track | 22.21 | 51.768 | 0.151 | 3.41 |
| Plan | 22.21 | 54.510 | 0.133 | 7.79 |
| Insights | 22.21 | 57.847 | 0.150 | 3.58 |
| Care | 22.21 | 51.717 | 0.146 | 3.41 |
| Eva repeat | 22.23 | 54.034 | 0.127 | 3.56 |

The independent 90-second Eva repeat adds 1,845 full-detail completions and 16 more complete windows. The narrowest had 111 frames. In the pair bounding the largest gap, offers were 44.485 ms apart. The later frame's timer was 0.377 ms late. The drawable wait was 0.013 ms and encoding to callback was 10.766 ms. The new timestamps place 10.484 ms between GPU end and callback. Callback to observation took 0.082 ms, which includes a 0.005 ms lock wait, 0.015 ms holding the lock, 0.007 ms finishing the mailbox and 0.043 ms waiting for the main actor.

This pair rules out a long wait for the actor on that particular frame. It cannot explain the old 148.341 ms gap or establish a general fix. Keep the failures, the 100 ms limit and the separate device gate.

The [separate recording analysis](visible.json) found movement through 25 seconds with title registration of 1.0 at all five checkpoints. At a mean change of 0.5 on the 8-bit luminance scale the Eva crop yielded 22.8, 22.4, 22.4 and 22.2 changes per second. The Home crop yielded 23.2, 23.0, 23.0 and 23.0. The timestamp filter excluded five Eva frames and no Home frames. Compression and capture cadence affect these estimates. These observations do not enter the unrecorded benchmark.

### Additional pair after the composer change

The I build repeated each primary workload without recording. It kept the same asset catalog and Metal library. Both 90-second markers matched the requested scene and the 590 × 1278 render size. The two 83-second measurement windows contained 3,689 completions and 32 full five-second intervals. The narrowest interval had 111 completions. There were no replacements or reduced frames.

| Route | Mean fps | Worst gap in ms | GPU p95 in ms | CPU % of one host core |
| --- | ---: | ---: | ---: | ---: |
| Eva Dawn | 22.22 | 53.215 | 0.136 | 3.70 |
| Home Morning | 22.23 | 55.647 | 0.133 | 3.82 |

The later J change concerns Plan at large text sizes. It has a separate build and interaction check. All simulator pairs record completion. Only the hardware series records presentation time.

## Verification scope

The ReleaseQualification runs used the LifeBoard workspace, scheme and dedicated artwork simulator. The G test invocation passed 217 selected unit tests and three UI tests. H passed 219 unit and eight UI tests. I passed 48 unit tests and two UI tests, including the scroll, capture and maximum-text navigation checks. J passed 14 unit and two UI tests, including a new geometry and day navigation test. The [per-test record](checks.json) lists 265 distinct unit tests and 25 distinct UI scenarios that passed across revisions. Initial failures included live versus preview care geometry, long-list reachability, guide scrolling and navigation. The guide, closed-day, keyboard, command draft, onboarding disclosure and navigation retests used synthetic data. In H, clearing an unmatched query brought the original task back. The protected weekly reflection route opened. Manual Body capture opened twice and the wellness controls remained hittable. Empty task submission kept the composer open. Entering a title enabled its action. Navigation and capture worked at the largest text size, and Life Map and onboarding back-navigation passed. The last Settings-specific refinements were checked through standalone captures separately from this selection. The package test build succeeded. A skipped optional export was not counted as a pass.

The artwork checks covered 444 packaged assets and 88 lighting datasets. The new Home treatment reuses the authored scenery directly. A new illustration or Blender pass would add detail in precisely the area that needed less of it.

### Engineering checks and open failures

- The workspace lockfile is the single source of package pins. The separate Xcode project lockfile had conflicting versions. The local simulator, package test build, signed arm64 app and extensions built from the workspace. The dependency and target checks in [iOS CI](https://github.com/Saransh-Sharma/Tasker/actions/runs/52170207803) advanced to the directory check.
- That job failed on HomeCards with 20 files against a limit of seven and Eva Conversation with 25 against 24. The unit, performance and screenshot jobs were skipped. The independent [Eva Cloud audit](https://github.com/Saransh-Sharma/Tasker/actions/runs/52170207827) reported 12 moderate, eight high and two critical findings. These observations apply to 13600b0. Follow the status of the current PR head separately.
- Six frozen contracts differ locally. They cover storage keys, coding and raw values, Core Data names, App Group files, deep links and router literals. Neither baseline was relaxed. On this Mac the missing watchOS 26.5 simulator runtime prevented Watch builds and the two compiler file lists needed by the membership guard. Direct SDK type checks succeeded for Watch and its widget. Installation and complications remain unverified.
- Local checks passed for 981 accessibility identifier expressions, 854 localization keys, keyboard exits, file sizes, design tokens, material rules, launch and platform parity, SwiftLint against the 58-finding baseline and module boundaries across 1,347 files in 29 modules. The 19 Python tests cover measurement contracts, shaders, device receipts and the synthetic model comparison.
- The Debug [offline model check](../validation.md#local-eva-timing) reads the catalog without normalizing stored preferences or pruning caches. It pins the selected model to a dedicated offline evaluator and reports timing for a synthetic request and optional immediate repeat. No personal conversation or hardware model run supplied performance data here.
