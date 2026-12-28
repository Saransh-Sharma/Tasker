# LifeBoard idle frame pacing

See the [follow-up review](depth-review.md) for the subsequent build, scene-specific timing and accessibility changes. The measurements below are the original comparison.

## What changed

The earlier [pacing pass](pacing.md) occasionally dropped below 20 fps on EVA. In a repeat run the largest gap between completed frames was 217.3 ms. The slowest wait for a drawable was 93.1 ms and the 95th percentile of GPU execution was 0.155 ms. The earlier counters do not tie those events to the same frame. Sampling EVA separately found main-thread work in SwiftUI gradient stroke rasterization. Sampling itself interrupted the process, so that session is excluded from the timing comparison.

- **Frame delivery** uses a serial worker for each scene. One job owns the temporal history textures. A frame arriving during a long drawable wait can replace the waiting pose. GPU completion hands the worker the newest pose directly. A stalled main thread can delay the next sky update, but it no longer holds the worker busy after the GPU has finished. Resizing, detaching, memory pressure and GPU failure retire the old worker and discard its waiting pose.
- **Glass highlights** use a retained gradient with a one-point outline. The outline is built from the same continuous rounded rectangle when bounds or corner radius change. Moving light updates the gradient stops. The overlay ignores touches, and native glass, legibility treatments and accessibility fallbacks stay in place.
- **Cadence** runs at a 45 ms interval during ordinary idle Depth scenes. That allows approximately 22.2 updates per second, leaving headroom above 20 without keeping the 30 Hz interaction display link active. The lightweight animated fallback requests 20 Hz at idle. Low Power Mode and streaming responses still request 10 Hz. Reduce Motion, still artwork, hidden scenes and thermal limits take priority.
- **Artwork** uses the same texture inputs, linear lighting and postprocessing. The landscape is submitted before the sky layer updates for the same timestamp. Three display buffers and the existing pair of temporal textures remain in use. No extra full-screen render target is allocated.

## Simulator results

All 61 fixtures passed. The [timing data](idle-results.json) contains 11,243 successful frames over 506 measured seconds. Each of 96 complete five-second windows reached at least 22.0 fps. Look and Feel settings had the largest gap across the app at 80.1 ms. No measured frame used the lower quality budget. No waiting pose was replaced during the measured intervals.

| Screen | Idle s | Mean fps | Lowest 5 s fps | Gap p95 ms | Maximum gap ms, before → after | CPU %, before → after |
| --- | ---: | ---: | ---: | ---: | ---: | ---: |
| EVA | 83 | 22.23 | 22.0 | 51.6 | 217.3 → 71.1 | 6.38 → 3.44 |
| Home | 83 | 22.23 | 22.2 | 50.9 | 74.9 → 58.5 | 6.00 → 3.52 |
| Track | 14 | 22.21 | 22.2 | 50.6 | 59.8 → 56.9 | 2.75 → 3.01 |
| Plan | 14 | 22.21 | 22.2 | 50.2 | 65.0 → 60.4 | 9.25 → 6.92 |
| Insights | 14 | 22.21 | 22.2 | 52.7 | 60.2 → 57.2 | 2.77 → 3.31 |
| Care | 14 | 22.21 | 22.2 | 50.2 | 59.3 → 54.6 | 2.82 → 3.07 |
| EVA settings | 14 | 22.21 | 22.2 | 51.4 | 61.7 → 55.4 | 2.81 → 3.62 |

The [baseline measurements](idle-baseline.json) use the repeat run that produced the EVA stall and the earlier five shorter runs. Previously the busy counter measured all ticks that arrived before the main-thread acknowledgement. It now counts discarded waiting poses. EVA's slowest drawable acquisition fell from 93.1 to 21.2 ms. CPU use fell on the two long runs and Plan. Four of the shorter checks used 0.25 to 0.81 percentage points more of one host core. The faster cadence adds GPU submissions. Phone energy measurements remain open.

The other 54 fixtures each cover a five-second idle window. These include both panels, associated route values, settings destinations, dark appearances and recovery after a missing item. The Focus fixture has no session in progress. The route sweep cannot establish sustained timing for every data set, permission state or interaction.

## Visual checks

The [current screenshots](current/README.md) come from a 14-pair comparison at matching simulator positions. Card suggestions, timestamps, the keyboard and the chat history list can change between runs. In the EVA dawn comparison the top 110 points matched pixel for pixel. Across the entire capture, 99.5% of pixels differed by fewer than five levels in all three 8-bit channels. The scene catalog and Metal library were byte-identical between the measured simulator builds.

Separate 26-second recordings of EVA and Home showed motion in the flock, celestial disc and lake across seconds 19, 21 and 25. The sampled title ink stayed registered. At the earlier half-step luma threshold the four five-second windows in the video gave 21.6–23.2 visible changes per second for EVA and 22.2–22.8 for Home. The [threshold comparison](idle-visible.json) shows how this depends on the size of the change. At a stricter 0.75 step many subtle Home changes fall below the cutoff. Codec noise can also increase the apparent rate. Seven frame pairs had out-of-order timestamps and were excluded across both clips.

All 42 selected unit tests and five UI tests passed. The UI checks covered tab navigation, returning from EVA, scrolling and capture, the composer, keyboard clearance, command drafting and the EVA disclosure during onboarding. Both fallback fixtures reported composite rendering. The signed arm64 preview passed strict code-signature verification.

## How to reproduce

Use a dedicated iPhone 16 Simulator with a Debug build installed. The capture helper resets and seeds the test workspace on each launch. Use a fresh output folder. Leave recording off for timing runs.

```sh
mkdir -p "$OUT"
app=$(xcrun simctl get_app_container "$SIMULATOR_UDID" com.saransh1337.To-Do-List app)
shasum -a 256 "$app"/{LifeBoard.debug.dylib,Assets.car,default.metallib} >"$OUT/measured.sha"
for duration in 90 21 12; do
    shasum -a 256 -c "$OUT/measured.sha" || exit 1
    python3 scripts/scene_art/capture.py "$SIMULATOR_UDID" "$OUT/$duration" \
        $(python3 scripts/scene_art/scene_routes.py "$duration") \
        --observed --measure-idle "$duration" --minimum-idle-fps 20 --wait 3
done
python3 scripts/scene_art/verify_cadence.py "$OUT" 90 21 12 --all-routes
```

The clock starts with the first successful frame. The measured interval begins at six seconds and ends one second before the final marker. This excludes startup, interaction pacing and the final pending presentations. Each complete non-overlapping five-second window must have at least 100 frames. The mean includes any final partial window. The verifier also requires a maximum gap of 100 ms, a 590 × 1278 landscape, full detail on every measured frame and the expected route and rendering path. The gap threshold is a separate regression check for hitches. The simulator cannot prove a 50 ms deadline for every displayed frame.

Hardware Debug previews can record actual Metal presentation times. The simulator SDK only exposes command-buffer completion for this test, observed on the main thread. Simulator CPU percentage is relative to one host core. Device power, thermal behavior, physical presentation timing and release sign-off require a separate [hardware check](validation.md).


### Reproduce the visible motion check

Use the same simulator and build as the timing check. Run recording separately
because capturing and encoding video changes the workload. The scripts use
FFmpeg, ffprobe, Pillow and NumPy.

```sh
python3 scripts/scene_art/capture.py "$SIMULATOR_UDID" "$OUT/motion" \
    home:morning eva:dawn --observed --wait 4 --motion --duration 26
.venv/bin/python scripts/scene_art/check_motion.py --short "$OUT"/motion/*-mixed.png
.venv/bin/python scripts/scene_art/check_visible_cadence.py "$OUT"/motion/*.mp4
```
