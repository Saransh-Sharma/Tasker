# Adaptive Depth validation

The [post-submission review](home-relevance/ci-and-pacing.md) covers the CI repairs, frame delays, Eva history changes and retained misses. Release still defaults to Atmosphere.

The [latest Home and Eva review](home-relevance/README.md) preserves partial, failed and passing runs. On an approved Debug device, the existing initial destination argument `-LIFEBOARD_INITIAL_DESTINATION=eva` or `-LIFEBOARD_INITIAL_DESTINATION=home` selects a root alongside `-LIFEBOARD_PREVIEW_DEPTH -SKIP_ONBOARDING`. Verify the actual surface including any restored leaf. Never use the simulator seeder on a personal installation.

> Historical measurement record. Paths under `build/` refer to local outputs. See the [current gallery](current/README.md) and [follow-up simulator results](depth-review.md) for checked-in evidence.

This is the development build of LifeBoard. Depth is the initial tier in Debug. A saved Still, Atmosphere or Depth choice takes priority and the user can switch back. Release retains the previous Atmosphere default until the hardware tests below pass. The build condition `LIFEBOARD_ADAPTIVE_DEPTH_DEFAULT` promotes the new initial tier without migrating anyone’s settings. Use it consistently in the app and test targets.

The [20 fps measurement report](idle.md) supersedes the [first pacing pass](pacing.md) and the earlier frame counts below. The [current screen gallery](current/README.md) shows the measured build. The [earlier execution record](execution.md) covers the updated water, lighting, materials, EVA, cross-screen treatment and test runs. The results here document the earlier preview and its hardware acceptance procedure.

## Comparing the artwork

The [screen inventory](surfaces.json) lists five roots, 39 route cases, 13 settings choices and 181 feature presentation declarations. Some declarations are conditional or use the same host. It is an inventory of source code, not a count of independently tested screens.

The local comparison viewer (`build/Alive/index.html`) presents original PNGs from the iPhone 16 Simulator at 1179 × 2556 pixels. The portable viewer (`build/Alive/LifeBoard-phone.html`) embeds smaller JPEG previews of the same pairs. Tap to switch at the same scale. The artwork library (`build/Alive/art/index.html`) compares 217 still images with their earlier versions. These local build products are separate from the source-controlled design assets.

The starting app already used the first Blender artwork. The before captures show that development build, not the unmodified Git revision. The [archived review summary](capture-summary.json) preserves build IDs, route counts, video hashes and frame measurements. The pair index (`build/Alive/pairs.json`) records SHA-256 hashes for the binaries, assets, shaders and both screenshots. The runner checks the reported destination, camera phase and a fresh Metal completion on the updated app. The older baseline has no route instrumentation. Still captures freeze the environmental time. The task fixture, keyboard suggestion bar, automatic scrolling to the focused field and running Plan clock can differ between launches. Do not interpret the changed pixel area as a quality score. The Journal destination in this fixture is Journal search.

The gallery covers the five roots in both appearances, all six solar phases on Home in both appearances, and a selection of details and sheets. The additional editor, settings and EVA review (`build/Alive/extra-final/index.html`) is separate from the matched pairs. The task editor opened from Home and the sheet opened from EVA have distinct implementations. The settings pass uncovered horizontal overflow in Calendar & Health and labels breaking mid-word in Notifications. Moving status text below the main labels and reserving the switches’ intrinsic width restored the layout at 393 points.

During review we found opaque backgrounds on the transparent studio renders, text softened by a group effect on the dock and composer, and solid backgrounds hiding the sky at the top of several detail screens. The current version uses transparent Cycles exports, native glass around the controls and a gradual transition from the sky to paper behind reading areas. The capture card hides the decorative scene once a person types a title.

## Measured checks

- Blender and packaging checks covered [444 runtime files](runtime.json), including static brand assets, two Journal bundles, EVA art and launch media. The identity checks covered 125 source images and 214 animation frames. The [lighting manifest](lighting.json) now contains 88 data assets, including 78 matched lighting variants and the subsequent reservoir bake. Sixty of those variants have transparent studio backgrounds. Map dimensions, tile seam, shoreline isolation, film table ordering and all six light fields passed the numeric checks.
- The Home validator reported 228 entries, 44 accepted production scenes and zero errors. Its pre-existing list of unapproved historical UI references remains separate.
- The policy harness sampled 288 combinations of settings, motion, battery state and temperature. It exercised sustained pressure, recovery and another period of pressure. One simulated hour at 10 Hz checked wind and phase continuity. The harness does not measure energy.
- [Metal diagnostics](metal-timings.txt) ran 36 combinations of camera phase, resolution and effects on the Mac's Apple M4 GPU. At 590 × 1278 with temporal resolve and scroll shutter enabled, medians ranged from 0.277 to 0.364 ms and the 95th percentiles from 0.996 to 2.042 ms. Each row includes 60 GPU samples after warm-up. These are offscreen measurements. They exclude UI composition, glass, input latency and phone thermal behavior.
- The earlier preview targeted 30 Hz during activity and 15 Hz after five quiet seconds. For the current idle interval see [frame ownership and recovery](README.md#frame-ownership-and-recovery) and [idle pacing](idle.md). Low Power Mode and streaming EVA replies target 10 Hz using lightweight motion. It drops the expensive scene pass before it gives up motion. Still, Calm, disabled app motion, Reduce Motion, serious heat and invisible scenes pause the scenery. These settings do not throttle the system keyboard or native controls.

## What continued to move

The Home recording (`build/Alive/motion/home-morning-light-mixed.mp4`) and EVA recording (`build/Alive/motion/eva-dawn-light-mixed.mp4`) show the same simulated device, app binary, Metal library and asset catalog used for all 32 updated stills. The recordings are silent 786 × 1704 H.264 transcodes of the simulator output. Each runs for about 95 seconds. Frame counts below come from the app, independent of the video's frame rate.

| Untouched scene | Completed Metal frames | Elapsed time | Mean presentations per second |
| --- | ---: | ---: | ---: |
| Home, morning | 1,338 | 90.034 s | 14.85 |
| EVA, dawn | 1,348 | 90.032 s | 14.96 |

Review measurements (`build/Alive/review.json`) include hashes, route names and sampled areas. At 19–21 seconds the Home flock, sun and lake regions each changed, and EVA's header changed. At 62–64 and 65–90 seconds, scenery remained in motion. Solid dark title pixels stayed registered in the sampled screens. The test covers the decorative layer in the simulator, not frame pacing while scrolling on an iPhone. The same sample coordinates for the lake on Home cover controls on EVA.

For an additional check, header samples (`build/Alive/motion/headers.json`) compare the fifth percentile of title luminance with the tenth percentile of a four-point sky strip just above the text. Across 11 time points, the minimum estimated ratios were 10.05 to 1 for the Home greeting and 8.68 to 1 for the EVA title. These are estimates for two headings in light appearance, not an accessibility certification.

The Run Tests action passed all 10 selected XCTest cases on iOS Simulator. These cover default and explicit preferences, motion settings, thermal constraints, the shared clock, EVA lifecycle, phase continuity and sustained GPU pressure. The paired screenshots and recordings ran before the final corrections to the separate task editor and settings rows. The additional screenshots identify their own executable. Both builds share the same shader and asset hashes.

## Physical preview

For version 2.3.0 (8), see the [first phone check](depth-review.md#first-phone-check).
It records the full-size landscape, the short presentation sample and the
missing sustained measurements.

### Earlier preview

The signed development preview installed and launched on the paired iPhone 15 Plus. The app reported a native glass widget and a Metal completion at 26.68 seconds with 309 frames in one run. The phone selected the smaller 430 × 932 surface. Subsequent checks could not establish uninterrupted rendering at 65 or 90 seconds. Preview receipts count scene drawing and widget appearance. They do not capture private phone screenshots or prove that the user was still looking at the app. The simulator is the source of both videos.

The iPhone became unavailable to Xcode before the editor and settings refinements could be installed. The signed Debug product passed deep signature and checksum verification. The local install and launch command (`build/Alive/Install and Open LifeBoard.command`) targets the paired phone. It checks the build hashes and bundle ID before installing, then opens the Depth preview. It neither resets the app nor seeds the device with the simulator workspace. The command depends on the current local build directory and a valid development profile.

## Limits of the rendering model

Cycles produces the camera-matched terrain, glossy surfaces, shadows and direct and indirect lighting. The Metal pass reuses the terrain reflection and estimates changes to the water, sky and disc highlights from the surface slope and view angle. It cannot reveal off-camera geometry. The illustrated subjects interpolate between two Cycles renders under the same environmental clock. They do not cast new rays on the phone. Independent high-contrast UI, text, system symbols and personal photos stay outside the temporal resolve, bloom and shutter. Reduced transparency and high contrast can suppress decoration. The design intentionally keeps system dialogs and protected content separate from the scenic treatment.

## Hardware checks still required before rollout

### Collect display timing

1. Use the signed Debug build with `-LIFEBOARD_PREVIEW_DEPTH`. Do not apply the
   reset or seed arguments from the simulator harness to a personal device.
   The preview override lasts for the launch and leaves the saved detail intact.
2. Run Home and Eva separately. Start a fresh launch for each, open the target
   promptly and leave the screen untouched for at least 90 seconds. Confirm
   the active screen and watch for interruptions. Match the launch, process
   and scene. Use a single session for the full measurement. The inset
   preview has separate receipts.
3. Check the new `Library/Caches/LifeBoard-frames.txt` receipt. Require a fresh
   timestamp, the expected phase, a full 90-second milestone and `source=drawable`.
   On a phone, the idle frame count comes from nonzero presentation timestamps.
   A simulator receipt instead reports `source=completion`. Record the actual
   drawable size, reduced frames, busiest interval and maximum drawable wait.
   The simulator's 590 × 1278 size is specific to its screen.
4. Compare mean rate, every complete five-second count, the 95th percentile gap
   and the longest gap to the [idle criteria](idle.md). Record the device, OS,
   build, thermal state, display brightness and active power mode. If a screen
   misses the target, isolate drawable waits, GPU work and main-thread work
   on a separate profiling run.

### Compare successive launches

Use [the offline series check](../../../scripts/scene_art/verify_device_series.py) on local receipts. Each launch folder contains a private devicectl `launch.json`, a `started` file holding the Unix time immediately before launch and one `sample.*` directory per poll with the three receipts. Keep those folders local.

```bash
python3 scripts/scene_art/verify_device_series.py --asset CelestialMorningBackground \
  --pair "$TRIALS/home1" "$TRIALS/eva1" \
  --pair "$TRIALS/home2" "$TRIALS/eva2" \
  --pair "$TRIALS/home3" "$TRIALS/eva3"
```

Use the expected phase. The tool rejects mismatched launch, scene, appearance, viewport and session data. It counts repeated polls of one milestone once and checks earlier complete windows against the final marker. A second copy of a launch cannot qualify as a repeat. Keep any failed trials and their individual observations separate. Run the single-sample verifier to investigate a rejection. Review any export before publishing it.

The maximum presentation gap can be decomposed using the two correlated frames. Add the offer interval, the change in elapsed time from offer to callback and the change in event time relative to callback. The two changes are signed and reported in microseconds as `offerToCallbackDelta` and `eventMinusCallbackDelta`. A callback may follow hardware presentation. The final term is an offset change, not a measure of work done by the main thread. Boundary gaps can have no frame pair and still count against the 100 ms limit.

### Exercise energy, accessibility and interaction

- Compare cold and warm launches, frame pacing, memory and heat over repeated navigation on iPhone and iPad. Check covered views, cancellation, resizing and memory warnings. Measure hitches during gestures against the 5 ms per second target.
- Run matched, unplugged energy traces for the previous idle state, continuous Depth and the reduced path. Keep screen recording and heavy tracing off during power measurement. The net battery cost remains unknown.
- Repeat with Low Power Mode on real hardware. Exercise VoiceOver, the largest Dynamic Type sizes, Reduce Motion, Reduce Transparency, Increase Contrast, right-to-left layouts and the complete set of private flows. The older [large type review](README.md#earlier-artwork-review) records a pre-existing header issue.
- Exercise local EVA generation with a fixed model, prompt and warm state. Measure first token and sustained throughput against the 5% target. Test stop, retry, audio, keyboard, draft restoration and dismissal. No customer message was sent for these checks.
- Check marketing version and build number across the app and both extensions at every archive. The 2.3.0 (8) archive corrected the earlier mismatch.

## Local Eva timing

Use a dedicated test environment with a supported model already installed and cached, disconnected from the network. Keep hardware, model revision, reasoning settings, thermal state, app state and renderer policy matched between builds. Use a fixed synthetic request. Do not run the simulator data fixture on personal hardware. Do not change the person's selected provider, download weights, authorize services or send chat requests.

The Debug smoke probe accepts `-LIFEBOARD_LLM_RUN_SMOKE` and an exact installed catalog name in the `LIFEBOARD_SMOKE_MODEL` environment variable. Set `LIFEBOARD_SMOKE_WARM_REPEAT=1` for a second pass with that model loaded. The probe uses a dedicated evaluator and pins the offline runtime before prompt construction. A missing model produces no timing. The first pass starts with an unloaded evaluator. OS caches can remain warm. Neither pass measures the live composer.

Retain three complete first/repeat pairs per build, preserving any failures separately. Use the same probe on both builds. Keep the six fields below from each `llm_runtime_smoke_timing` event in order as an array of string dictionaries. Omit all other log content. Do not include output, user data, device names or identifiers. Discard no failed run when reporting qualification.

| Field | Meaning |
| --- | --- |
| `model_name` | Exact registered offline model |
| `warm_repeat` | `false` on first load and `true` on the immediate repeat |
| `model_prepare_ms` | Preparation interval before prompt execution |
| `first_token_ms` | Elapsed time from the generation request to first token callback on the main actor |
| `generation_tokens` | Count generated by the evaluator |
| `end_to_end_tokens_per_second` | Count divided by total generation time including prefill, excluding preparation |

Use `python3 scripts/scene_art/verify_offline.py before.json after.json`. Compare the two states separately. Median first-token latency may rise at most 5% and median end-to-end throughput may fall at most 5%. Inspect the individual samples, preparation cost and token counts alongside the summary. Missing markers, timeouts, cancellation, model changes or a fallback leave the comparison incomplete. Test the comparator using `python3 -m unittest discover -s scripts/scene_art -p 'test_verify*.py'`. Arithmetic checks alone cannot qualify a model.
