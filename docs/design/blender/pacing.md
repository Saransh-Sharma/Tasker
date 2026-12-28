# LifeBoard idle animation and artwork

> Historical measurement record. Paths under `build/` refer to local outputs. See the [current gallery](current/README.md) and [latest simulator results](idle.md) for checked-in evidence.

See [the 20 fps follow-up](idle.md) for current idle scheduling, glass rendering and app-wide checks. This page records the earlier 15 fps target.

The [previous execution report](execution.md) covers the Blender work and the first adaptive preview. The new comparison starts from that preview. The paired screenshots (`build/Pacing/index.html`) and offline phone gallery (`build/Pacing/LifeBoard-phone.html`) use matching simulator positions, appearance, viewport and phase. The earlier artwork comparison (`build/Pacing/overall/index.html`) uses the older catalog where the same view was available. Task suggestions, clock text and keyboard state can vary in the test workspace.

## Rendering changes

- One visible Depth scene drives the landscape, water and retained sky layers. The renderer samples elapsed time for every pose. It does not ask SwiftUI to recreate the landscape, the stars, the flock and the sun on each frame. Only the small bird silhouettes need a new path.
- During interaction a display link requests 30 updates per second. After five quiet seconds it stops and one coalescible timer takes over at 50 ms intervals. The 20 Hz target divides 60 and 120 Hz displays evenly and allows some headroom above 15 fps. A missed callback skips ahead to the current pose. There is no replay queue.
- The landscape writes opaque pixels. Wide layouts keep the feathered edges. A single GPU job can run at a time and the compositor may hold two previously submitted drawables. A third 590 × 1278 BGRA buffer costs approximately 2.88 MiB before alignment. The previous pair of temporal history textures and the bounded lighting cache are unchanged.
- The native sky and lightweight Canvas share the same colors, flight paths and cloud source. The six dayparts retain the same Blender imagery, film transform, temporal treatment, bloom and motion blur. The two GPU budgets and recovery thresholds are unchanged.
- Cloud cover reaches the still-life shade and the glass highlight through small views isolated from the foreground. Changes below a single 8-bit step are ignored on the illustrated cards. The sky uses unrounded phase values. EVA's optional sprite companions use discrete Core Animation frames at the original playback rate.
- Widget artwork now fits the desk and contact shadow into the available area. EVA's welcome artwork uses a panoramic composition above the prompt. Settings gets category illustrations where space permits. Secondary backgrounds reveal sky and water at the edges while keeping the reading area quiet. Care reserves the space between its title and action for the illustration.
- Low Power Mode and streaming responses retain a lightweight 10 Hz motion target. Still, Calm, Reduce Motion, hidden roots, full-screen coverage and serious thermal pressure stop continuous landscape work. Increased contrast and reduced transparency use solid surfaces. The app preserves saved preferences. The initial release default still depends on the [device checks](validation.md).

## Measuring the result

Use a dedicated simulator. The capture helper resets and seeds the test workspace at each launch. Do not run these commands against personal data. From the project root, use a fresh output directory.

```sh
python3 scripts/scene_art/capture.py "$SIMULATOR_UDID" "$OUT/final-tabs" \
    track:twilight plan:morning insights:goldenHour settings-eva:morning care:morning \
    --observed --measure-idle 21 --minimum-idle-fps 15 --wait 4
python3 scripts/scene_art/capture.py "$SIMULATOR_UDID" "$OUT/sustained" \
    home:morning eva:dawn --observed --measure-idle 90 --minimum-idle-fps 15 --wait 4
python3 scripts/scene_art/verify_cadence.py "$OUT" final-tabs sustained --target 15
```

The app samples time from the first completed landscape frame. Measurements begin at six seconds, one second after idle pacing takes over. The last second is reserved for pending callbacks. A pass requires 15 fps over the entire measured interval and in each complete, non-overlapping five-second bin. The mean includes the final partial bin. The verifier also requires the normal 590 × 1278 scene resolution and zero reduced-quality frames. It rejects missing screens, duplicate reports and mismatched builds.

The simulator SDK omits Metal's drawable presentation callbacks. Simulator measurements count successful command-buffer completions observed on the main thread. They include scheduling delays. The signed Debug preview records nonzero Metal presentation timestamps on hardware. The tests log no user content. The CPU figure describes a percentage of one host core. Neither CPU time nor GPU time establishes battery life.

The first comparison used the previous counter over 21 seconds including launch. Home measured 12.68 and EVA 11.95 GPU completions per second. The new steady-state window is stricter. Initial trials with display-link pacing produced 15.79 and 18.14 respectively. After the idle clock change, Track occasionally stalled with two display buffers. A process sample included waits in `CAMetalLayer.nextDrawable`. The first run with three buffers reached 20 fps on Track. The diagnostics now report the maximum buffer acquisition wait and the number of busy ticks separately from GPU cost.

## Simulator results

The [raw five-second counts](pacing-results.json) include the size, CPU cost, frame gaps, GPU cost, skipped ticks and slowest drawable acquisition for each run. Times below are milliseconds.

| Scene | Idle seconds | Completions | Mean fps | Lowest 5 s fps | Gap p95 | Largest gap | GPU p95 | CPU % |
| --- | ---: | ---: | ---: | ---: | ---: | ---: | ---: | ---: |
| Home | 83 | 1660 | 20.00 | 20.00 | 66.5 | 87.0 | 0.133 | 5.9 |
| EVA | 83 | 1660 | 20.00 | 20.00 | 71.6 | 83.3 | 0.128 | 6.8 |
| Plan | 14 | 280 | 20.00 | 20.00 | 56.6 | 65.0 | 0.145 | 9.3 |
| Track | 14 | 280 | 20.00 | 20.00 | 56.7 | 59.8 | 0.138 | 2.7 |
| Insights | 14 | 280 | 20.00 | 20.00 | 57.0 | 60.2 | 0.134 | 2.8 |
| EVA settings | 14 | 280 | 20.00 | 20.00 | 58.5 | 61.7 | 0.111 | 2.8 |
| Care | 14 | 280 | 20.00 | 20.00 | 55.6 | 59.3 | 0.131 | 2.8 |

One EVA settings launch timed out while waiting for the 21-second marker. A separate run of the same build completed the full interval. Its results are included above. The timeout remains unexplained. No dropped or unreported sample was counted as a successful measurement.

## Screen and motion review

The screen gallery (`build/Pacing/extra-final/index.html`) covers 63 captures, including the five main tabs, all 39 declared route cases and 13 settings destinations. Receipts record the route, associated value when relevant, active daypart and renderer. The missing-record examples deliberately exercise restoration after deletion. The Focus fixture has no active session and the Insights evidence fixture has no data. A route receipt verifies where the app opened. It does not establish that every action, permission state or text size has been exercised.

The recorded Home (`build/Pacing/motion/home-morning-light-mixed.mp4`) and EVA (`build/Pacing/motion/eva-dawn-light-mixed.mp4`) sessions are separate from the unrecorded timing runs. The iPhone 16 simulator clips include capture samples at 5, 15, 19, 21 and 25 seconds. In both clips the flock, disc and lake changed between 19 and 21 seconds and again between 21 and 25 seconds. The interior of the measured title glyphs stayed registered.

The visible motion estimate (`build/Pacing/visible.json`) uses open water below the content in each recording. It counts decoded frame pairs with a mean absolute luma difference above half an 8-bit step. In four consecutive five-second bins starting five seconds into the clips, Home showed 19.6–20.2 changes per second and EVA showed 18.4–19.4. Three Home pairs were excluded because of out-of-order capture timing. This heuristic can count codec noise or miss subtle changes. The report includes two other thresholds for comparison.

```sh
python3 scripts/scene_art/capture.py "$SIMULATOR_UDID" "$OUT/motion" \
    home:morning eva:dawn --observed --wait 4 --motion --duration 26
.venv/bin/python scripts/scene_art/check_motion.py --short "$OUT"/motion/*-mixed.png
.venv/bin/python scripts/scene_art/check_visible_cadence.py "$OUT"/motion/*.mp4
```

The final layout pass changed only the Care header, task capture preview and daily rituals. A separate simulator build supplies the replacement captures for Care, Capture, Start the day and Close the day. The gallery carries per-view build hashes. The long timing pass and video use the preceding build with the same scene renderer, artwork catalog and Metal library. The signed iPhone preview includes the layout corrections.

## Final build checks

All 39 selected unit tests and five UI tests passed. The checks covered visibility and time, comfort and thermal policies, sprite caching, artwork contracts, contrast, navigation back from EVA, keyboard and capture interactions, and the onboarding disclosure. The file-size and design-token checks passed. Both Home and EVA also opened with the explicit non-Metal fallback.

Short follow-ups on the revised layouts measured Home at 20.00, EVA at 19.79 and Care at 20.00 completed frames per second. The same binary then ran a second 90-second test on both main screens. Each row excludes the first six seconds and last second, as above. The detailed log stores these measurements under `finalSustained`.

| Screen | Mean fps | Lowest 5 s fps | Gap p95 | Longest gap | Reduced frames |
| --- | ---: | ---: | ---: | ---: | ---: |
| Home | 20.00 | 20.00 | 63.9 ms | 74.9 ms | 0 |
| EVA | 19.48 | 17.20 | 76.1 ms | 217.3 ms | 0 |

EVA skipped 39 update opportunities while a prior frame was still in flight. The longest wait for a drawable was 93.1 ms and the largest completion gap was 217.3 ms. All measured five-second intervals passed. The observed gaps warrant a hardware trace before drawing conclusions about frame pacing or energy on a phone.

The signed preview installer (`build/Pacing/Install and Open LifeBoard.command`) checks the expected iPhone, signature and build hashes before installation and opens the app with Depth enabled. No physical device was used for this pass. On-device display timing, sustained energy, thermal behavior, streaming latency and physical accessibility checks are still open.
