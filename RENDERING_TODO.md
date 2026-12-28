# LifeBoard rendering upgrade

- [x] Pin 27fd5681 in an isolated checkout, keep the original working tree intact.
- [x] Record the original iPhone 16 app before replacing runtime assets.
- [x] Review still-life and mountain pilots at phone width. Re-render all six dayparts.
- [x] Package 22 card families, 17 panorama families, six skies, beds, celestial layers and the remaining bundled art.
- [x] Validate scale files, runtime checksums, pose masks, embedded animation frames and vector dimensions.
- [x] Compile the app and Metal pipeline. Compare temporal sampling, motion blur and history invalidation on the host GPU.
- [x] Capture the four combinations of original and revised catalog and presentation. Record Depth and the explicit fallback.
- [x] Verify the pre-existing large-type Home layout issue against the original app.
- [x] Inspect the last secondary-screen revision and publish the comparison gallery.

## Continuous motion and Adaptive Depth

- [x] Replace the baked flock and fixed disc reflection with moving layers. Use the same light signal for the sky, lake and illustrated subjects.
- [x] Bake and validate the six lighting fields, water and sky masks, film lookup, and lit and shaded subject pairs.
- [x] Remove the 20-second cutoff. Exercise policy and thermal recovery, explicit tier preferences and window activity.
- [x] Apply native glass to floating controls. Inspect the editor, EVA, settings, dashboard and secondary screen treatments at phone width.
- [x] Compare matched views and check motion on Home and EVA beyond 90 seconds in the simulator.
- [x] Install and launch a signed Depth preview on iPhone 15 Plus and verify fresh widget and GPU receipts.
- [ ] Sign off the remaining physical phone and accessibility measurements in [validation](docs/design/blender/validation.md) before changing the release default.

## Release checks still open

- [ ] Physical phone and iPad performance, 3 cold and 3 warm sessions, sustained frame time, energy, memory and thermal behavior.
- [ ] Full placement coverage, actual navigation and VoiceOver interactions, privacy states, Reduce Motion, low power and GPU fault injection. Confirm the revised maximum-text header on physical devices.
- [ ] Review outstanding legacy UI design reference approvals. They are independent of the runtime scene files.

## Adaptive Depth follow-up

- [x] Publish the [execution record](docs/design/blender/execution.md) and [route and interaction checklist](docs/design/blender/interaction-matrix.md).
- [x] Bake six celestial masters and the packed wave map. Check the 444 runtime assets, 88 lighting datasets and transparent studio pairs.
- [x] Measure cold and warm texture setup, GPU time, motion, isolated ripple expiry, temporal reset and fallback.
- [x] Capture all five roots, 39 navigation route cases and 13 settings selections. Classify absent, empty and restored states separately.
- [x] Build and sign the local iPhone preview without a device install. Compile and link Watch and complication executables against the watchOS SDK.
- [x] Pass the selected [16 unit and five UI tests](docs/design/blender/test-results.json), including onboarding disclosure, EVA and Plan return.
- [ ] Sign and exercise the Watch targets in an installed destination.
- [ ] Repeat the physical and accessibility gates from the [validation plan](docs/design/blender/validation.md). Include sustained energy, latency while streaming and smaller-resolution p95 timing.

## Sustained idle cadence
- [x] Profile the existing Home and EVA timelines on the isolated simulator and pin visuals and rendering quality.
- [x] Remove repeated view-tree work and decouple display pacing from UI and GPU callbacks, preserving current quality and lifecycle limits.
- [x] Refresh shared glass, card artwork, feature backgrounds, EVA and settings, with opaque fallbacks for accessibility.
- [x] Measure steady-state cadence and the cost of Home, EVA, other tabs and secondary settings. Verify pixel fidelity, reduced effects and pressure handling.
- [x] Run 39 unit and five UI checks, verify the signed iPhone preview, and [record simulator results](docs/design/blender/pacing.md) separately from the remaining device checks.

## Twenty-frame idle pacing

- [x] Isolate the EVA hitch and compare it with Home under the same workload.
- [x] Bound pending work and remove main-thread dependencies in shared scene pacing. Keep visual effects and accessibility and power policies intact.
- [x] Check sustained throughput, five-second lows, longest gap, costs and fidelity across the active scenes. Check recorded movement separately.
- [x] Exercise lifecycle and rendering tests and package a signed iOS preview.
- [ ] Verify actual display timing and battery draw on the phone when available.

## Rendering branch review

- [x] Document the scene system, screen treatments, authoring workflow, motion and validation in the README and design guides.
- [x] Verify the staged source files, generated assets, repository links and simulator evidence.
- [x] Prepare the renderer and documentation commits for review against `master`.

## Simulator refinement and hardware readiness

- [x] Verify the PR head, signed Fluid preview, local measurement receipts, Blender catalogs and host Metal diagnostics.
- [x] Preserve the previous simulator build, reproduce the accessibility XXXL issue and compare the shared header and sheets at phone width.
- [x] Scope preview receipts to a foreground scene, capture quality transitions and enforce the scenic pixel cap.
- [x] Run 146 selected unit checks, including consent-gated Eva activation, cancellation, offline models, playback and scheduler retirement.
- [x] Exercise Eva and task interactions at normal and accessibility sizes. Inspect compact, wide and mirrored layouts.
- [x] Verify the iPad root switcher and the edge blend after reproducing the Plan tap failure twice.
- [x] Recheck light-appearance foregrounds on the Night plate and compare the full set of root captures.
- [x] Extend the sweep across all 61 fixtures, verify the non-Metal paths and run separate visible-motion checks.
- [x] Compare builds 6 and 8 under host contention and rerun the 12 misses at their original durations.
- [ ] Resolve the intermittent Eva gap with matched device traces. Keep the original and repeat failures visible.
- [x] Verify the two iOS extensions and prepare a new signed preview. Keep the original build.
- [x] Install and launch 2.3.0 (8) in place on the paired iPhone. Verify the new surface size and retain the failed duration check.
- [x] Document the extended measurements and update PR #94.
- [ ] Later, run hardware presentation, energy, thermals, local-model latency, gestures, VoiceOver, iPad and installed Watch validation. Keep release on Atmosphere.

## App Store update

- [x] Confirm LifeBoard 2.2.2 (7) is Ready for Distribution and select 2.3.0 (8) for review.
- [x] Prepare the App Store draft and release notes for 2.3.0. Select manual release after approval.
- [x] Verify Release settings and validate the 2.3.0 (8) archive with Apple.
- [x] Upload the new build, check processing, associate it with the update and submit for App Review. Apple confirmed Waiting for Review.

## Follow-up after the 2.3.0 submission

- [x] Match Eva's starter cards to the paper and glass hierarchy. Check prompt reachability, the consent path, large text and mirrored reading order.
- [x] Correlate the longest frame gap with per-frame work stages in Debug, keeping the release path and acceptance limits intact.
- [x] Rebuild and test on the disposable simulator. Compare against the preserved app. Save evidence and a restart brief separately from the submitted artifact.
- [x] Sign a separate arm64 preview and verify the app, Share and Widgets. Keep the submitted archive and personal installation intact.
- [ ] Isolate the 96.903 ms callback-to-main interval in the [failed Eva repeat](docs/design/blender/eva-starters.md#a-failed-repeat-on-eva). Check actual presentation on hardware before tuning.
- [x] Exercise starter selection from the guide during sheet dismissal with an unfinished command.
- [ ] Verify VoiceOver and real translations on hardware.

## Home relevance, glass and pacing follow-up

- [x] Confirm the rendering branch, review status, disposable simulator and preserved baseline.
- [x] Split frame delivery, lock, mailbox and main actor timing. Verify exact thresholds and complete workloads.
- [x] Compare unchanged, instrumented and optimized workloads. Retain failures and limits.
- [x] Remove decorative Home tile art, preserve native content and check the glass across phases.
- [x] Resolve empty Home content before packing. Reproduce a closed day with unscheduled work.
- [x] Protect guide selections through dismissal and test accessible prompts.
- [x] Verify trials, interactions, assets, guards and previews. Publish [sanitized evidence](docs/design/blender/home-relevance/README.md) including failed gates.
- [ ] Qualify physical presentation, power, recovery, gestures and offline inference before any default change.

## Legibility and tablet review

- [x] Record baseline contrast for dates, prompts, dimmed completed rows and glass in both appearances.
- [x] Verify secondary and tertiary reading roles against all foundation planes and flat semantic contexts.
- [x] Review phone-width light and dark captures, large type, mirrored layout and reduced effects.
- [x] Retain iPhone results locally and switch further hardware work to the wired iPad.
- [x] Verify 217 selected tests and repeat the three screen checks after correcting the Metal arguments.
- [x] Check the disabled create action in both appearances and the selected Journal lens at maximum text size.
- [x] Retest compact chrome, large-text capture and shorter composer hints with full accessible labels.
- [x] Verify the Plan date and capacity no longer share space with the day buttons at maximum type. Step forward and return to today.
- [x] Review the 61 registered fixture routes in both appearances. Keep the OCR flags and retest affected views.
- [x] Exercise Backlog search recovery, Body capture twice, weekly reflection, largest-size navigation, Life Map and empty task submission.
- [x] Isolate the synthetic MLX smoke harness from the account and test the 5% latency and throughput comparator.
- [ ] Run the paired synthetic workload with a fixed provisioned model on dedicated hardware.
- [x] Repeat the 90-second hardware launches on the latest verified preview on the wired iPad. Keep the iPhone free.
- [x] Resolve the two CI directory limits, six frozen contract differences and Eva Cloud audit. Confirm target membership on the hosted runner.
- [ ] Verify the Watch runtime locally when it is installed.

## Build 9 and iPad checks

- [x] Verify the latest signed preview and upgrade the wired iPad in place. Verify separate Home and Eva 90-second presentations.
- [x] Check the repeats against independent launches and unchanged presentation, resolution and quality limits.
- [x] Archive a separate build 9 using the tested app code, verify the app and both extensions, and validate the distribution archive.
- [x] Upload once, confirm processing and complete export compliance. TestFlight showed Ready to Submit for 2.3.1 (9) on December 28.
- [x] Withdraw 2.3.0 (8) at the owner’s request. Update the same iOS version record to 2.3.1, replace build 8 with build 9 and combine the release notes.
- [x] Verify manual release and submit only 2.3.1 (9). Apple confirmed one item submitted and Waiting for Review on December 28 at 13:21 IST. Version 2.2.2 remained live.
- [ ] Check the review outcome before any further action. Public release requires separate authorization.

## Post-submission pacing and CI

- [x] Keep the tablet free while locked. Repeat Home and Eva with the unchanged simulator gate, retain misses and investigate timer delivery separately from GPU completion.
- [x] Resolve the Home and Eva directory failures without adding exceptions. Validate the contract changes against the historical snapshot and branch point.
- [x] Repair the Eva Cloud dependency graph and run the verification workflow locally without deploying.
- [x] Exercise the changed code under ReleaseQualification and inspect the hosted CI results including the package and worker jobs.
- [x] Keep search result text on an elevated surface and exclude chats pending deletion from both history lists. Retain the first failed search assertion and UI attempts.
- [x] Guard every Swift import tree against missing output and compiler termination. Test the optional task-tracking policy without allowing a shim as a CI tool.
- [x] Separate the change in GPU completion delivery from GPU duration and the subsequent actor handoff. Verify that each timing breakdown reconstructs its peak.
- [ ] Recheck the full hosted matrix after the flowctl policy and simulator destination corrections. Preserve the existing full unit-test baseline.
- [ ] Trace the remaining Home callback stall and repeat the Plan and Eva navigation misses under controlled load. See docs/design/blender/home-relevance/ci-and-pacing.md.
- [ ] Qualify the new code on hardware with drawable timestamps and controlled cold and warm runs. Measure energy, thermal and power response, restoration, memory recovery, gesture hitches and fixed-model synthetic throughput before changing the Release default.
- [x] Run the complete hosted preflight selection twice after Debug test isolation, the 243-test expanded selection and both live UI paths. Run the Mac-only synthetic read-model benchmark separately.
