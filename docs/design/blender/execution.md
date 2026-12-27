# LifeBoard rendering and interaction plan

> Historical measurement record. Paths under `build/` refer to local outputs. See the [current gallery](current/README.md) and [latest simulator results](idle.md) for checked-in evidence.

For current results start with the [20 fps review](idle.md). The [idle animation follow-up](pacing.md) covers the subsequent scheduler, updated app-wide artwork and steady-state frame measurements.

The immediately preceding rendering preview is the baseline. The full comparison also preserves the earlier Blender build. The simulator executable starts with debdf1971deb, the catalog with 7d1b386ea4ce and the shader with cd3e400e6681. Keep its matched screenshots, source shader and measurements under build/Next. Track results and exceptions in this document.

## Targets and order of work

1. **Pin the comparison.** Use the same test-only workspace on a dedicated iPhone 16 Simulator. Hold appearance, daypart, viewport, font size and scene time constant for still pairs. Stress an uninterrupted 90 seconds separately. Keep the test reset off real devices. Check appearance, displayed page and active panel in addition to the launch arguments.
2. **Remove repeated work.** Use one bounded pool per Metal device for immutable lighting maps. Keep a window's frames, temporal history and drawable independent. Compare a cold upload, a repeated visit, a phase change, an alternating pair of phases and a purge. Target at least 10× less CPU preparation time on warm re-entry. Require the same texture contents and explicit eviction on background and memory warnings. This measurement excludes SwiftUI, frame presentation and first load.
3. **Improve actual image quality.** Use a tiling surface with normals, height and roughness for the lake. Scatter light along the horizon and move the water, sky, cast shadows, rim lighting and reflected disc together. Preserve the paper warmth, night colors and quiet character movement. Avoid swimming on static terrain, color steps in skies, water over banks and temporal ghosts after a cut. Use the same fixed camera before and after. A 10× fidelity claim would need an agreed reference and an error reduction to one tenth of baseline. Record resolution, samples, errors and visible improvements separately.
4. **Measure and budget the GPU.** Compare old and new kernels at the same sizes, phases, jitter, shutter and sample counts. Check cold history reset, a stable shore, all output pixels opaque, real motion, median and p95. Optimize expensive branches based on the measured result. Track total frame cost, high-water memory and hitch time alongside stages. Keep immediate downgrade for system pressure and gradual recovery. Never lower the UI refresh rate to meet a scenery target.
5. **Carry the treatment through the app.** Verify all five tab hosts, pushed destinations, compact sheets, covers, search results, settings and EVA. Share decorative state and cache resources across presentations. Keep native controls, editor identity, user data and accessible text outside the effects. Include a static treatment on surfaces that cannot host continuous rendering.
6. **Trace interactions.** Exercise scroll, flick, drag, back swipe, cancel, interrupted push, sheet resize, nested dismissal, tab reselect, keyboard focus, draft persistence, selection, voice input, context menus, undo, retry and restoration. Check both the action and its return state. Confirm no duplicate sends, taps, sync, health writes or background rendering. Exercise denied, empty, loading, offline, locked, error, recovery and destructive dialogs in a test workspace.
7. **EVA.** Test first use, device support, setup and download, model switch, permissions, cloud and local prompts, a streaming reply, stop, retry, speech, history, private entries, settings and a contextual sheet. Preserve composer focus, scroll anchor and partial drafts. Use synthetic local replay for rendering tests. Compare real first-token and sustained throughput with the same model and prompt on a supported device before rollout.
8. **Release and recovery.** Keep each expensive effect independently reversible. Preserve Still, Atmosphere, Depth, Calm, reduced transparency, high contrast, Reduce Motion and content protection. Exercise pressure, reactivation, unplugged power, large text, keyboard navigation, VoiceOver, right-to-left, iPad split view, Catalyst, widgets, Live Activities, Share and Watch. Never claim coverage solely from source counts. Keep the existing release default until the physical checks in [validation](validation.md) pass.

## Review gates

- [x] Index declared presentation sites, classify route cases and check every reported test against a capture or assertion. The remaining interaction cases are listed in the matrix.
- [x] Record updated measurements, same-position screenshots, known visual exceptions and build hashes.
- [x] Test frontmost motion past 20 seconds, visibility changes and graceful fallback.
- [x] Run unit tests and both simulator and generic iOS builds without installing on a phone.
- [ ] Measure real hardware gesture hitches, energy, thermal behavior, accessibility, EVA throughput and sustained rendering when hardware is available. Check 5 ms hitch time per second and no more than 5% regression in local EVA latency against matched baseline trials.


## Implementation and evidence

The [interaction matrix](interaction-matrix.md) maps every route and setting to its visual and behavioral checks. The [source index](interaction-surfaces.json) covers the app, Share, widgets, Watch, complications and local production packages. The inventory scans 1,365 Swift files and finds 497 with review locations. It includes conditional code and repeated use of common components.

### What changed

- Blender produces all six emissive solar and mineral lunar masters, plus a periodic normal, roughness and wave height field. The previous torus crater outlines are gone. Shared cloud occlusion, atmospheric scatter and transmitted water color shape the valley. The bright path follows the projected disc. Terrain reflections and contact shadows remain baked into the Cycles renders. The moving specular path is an approximation. The app does not ray trace live geometry.
- The Metal pass works on the landscape only. It uses a scene-linear lighting calculation and AgX output, velocity-dependent shutter, local highlight bloom and reprojected temporal history. The two histories now store log-encoded colors and an identity mask in RGBA8. With a 590 × 1278 viewport the unpadded history payload falls from 12,064,320 to 6,032,160 bytes. The texture pool retains four common maps and two recent plates, about 14.2 MiB before allocator overhead. Active command buffers and windows may hold additional references.
- Tabs, sheets and pushed details share the atmosphere environment. Cards, masks, glass and lighting follow the window's clock. Touch supplies only an age, without intercepting a gesture. The short reflection response expires after 1.6 seconds. Hidden, covered, background and streaming states cancel it. The live view avoids duplicate frame submissions. Low Power Mode keeps the cheaper ambient motion where permitted. Calm, Still and accessibility restrictions take precedence.
- EVA's typing interface, onboarding and animated character follow the same activity gates. Stable text, charts, dialog labels, keyboard and photographed user content remain outside the post-processing pass. The Share view, full-color widget backgrounds and Watch use static light treatments appropriate for their hosts. Tinted and dimmed modes respect system presentation.
- Reviewed the first lighting and reflection pass at phone size. Replaced a shaded orange sphere with an emitter, introduced lunar tonal variation, tightened the reflection and adjusted contrast. A second pass exposed apparent contact between the moon and the date selector. The final positioning reserves more space beside both the date and the menu.

### Performance

The [paired GPU results](gpu-comparison.json) use three alternating trials on this Mac's Apple M4. Each number is the median of the six phase results across three runs. Each individual result uses 60 timed command buffers after warm-up. The p95 column reports the median of 18 separate p95s. The diagnostic excludes scene mounting, UI, frame presentation and power. Changes of a few microseconds are too small to treat as sustained gains.

| Resolution and path | Earlier median, ms | Final median, ms | Earlier p95, ms | Final p95, ms |
| --- | ---: | ---: | ---: | ---: |
| 590 × 1278 spatial | 0.2060 | 0.2055 | 1.0190 | 1.1330 |
| 590 × 1278 temporal | 0.2705 | 0.2590 | 1.2040 | 1.0890 |
| 590 × 1278 temporal and scroll shutter | 0.2765 | 0.2720 | 1.4205 | 1.2245 |
| 393 × 852 spatial | 0.1460 | 0.1480 | 0.6900 | 0.7565 |
| 393 × 852 temporal | 0.1770 | 0.1730 | 0.8000 | 0.8940 |
| 393 × 852 temporal and scroll shutter | 0.1805 | 0.1830 | 0.7965 | 0.9165 |

At the smaller resolution, all three p95 measurements increased. Recheck these paths under sustained thermal load before changing the hardware budget. The interaction test separately checks that the water response leaves the upper third unaltered and disappears after expiry or loss of detail. It also checks all six phases, both sizes and all three effects configurations for an opaque output, motion and history invalidation.

The [texture pool test](../../../scripts/scene_art/check_texture_pool.py) compares the same final set of five textures after purging against reuse across two alternating phases. It preloads the data in both cases. Across eight warm-up requests and 64 timed requests, the pool avoided 360 uploads. The median CPU preparation time was 2,065.916 µs after a purge and 0.167 µs on a hit. The corresponding p95 values were 3,066.833 and 0.209 µs. This narrow comparison exceeds the 10× setup target. It does not measure the old executable against the new one. It excludes first load, I/O, history allocation and drawing. Neither the full app nor subjective visual quality has demonstrated a 10× improvement.

### Build and rollout

The isolated workspace produced a Debug iOS Simulator build and a signed arm64 iOS Debug build. Deep signature and executable, asset catalog and Metal library hash checks passed. The iOS bundle contains Share and Widget extensions. The saved preview (`build/Next/LifeBoard.app`) and installer (`build/Next/Install and Open LifeBoard.command`) stay local. The installer requires the paired, unlocked phone and never passes a reset flag. This pass did not contact the phone. A watchOS destination was unavailable in Xcode. Both Watch targets compiled and linked with swiftc against the local watchOS 26.5 SDK. Packaging, signing and running them still require an appropriate destination.

The new default remains enabled in development, with a saved user choice taking priority. The [physical acceptance checks](validation.md) still apply to release promotion. No device frame rate, heat, battery or on-device EVA throughput result can be inferred from the simulator.


### Simulator review

- The 32-pair gallery (`build/Next/overall/index.html`) uses the earlier Blender preview as a visual starting point. The 13-pair gallery (`build/Next/index.html`) isolates this additional pass. They share some screens. Both viewers preserve the same iPhone 16 framing, daypart and appearance at 1179 × 2556. A live clock, delayed seed arrival or keyboard can change foreground content. The previous software build is identified in each pair index. The earlier baseline did not provide typed path receipts.
- The additional routes (`build/Next/extra-final/index.html`) and matched views cover five roots, 39 route cases and all 13 settings selections. A typed receipt records the selected route, relevant payload, requested mode, visible host and first completed GPU frame. The capture sheet and EVA history also require the panel to have appeared. Every route is accounted for at least once. This does not establish every modal, state, layout, gesture or data operation.
- Seven detail captures exercise missing records. Focus shows an absent session. The evidence destination shows an empty summary. The restored weekly-planner path and the current weekly workspace share a destination. The first screenshots of Day Open and Day Close showed a disabled fallback. The runner now enables the ritual feature explicitly for these two paths. The old EVA intro stage is retired, so opening chat cannot demonstrate onboarding. The live data-use entry point belongs to the Ready screen.
- The Home recording (`build/Next/motion/home-morning-light-mixed.mp4`) and EVA recording (`build/Next/motion/eva-dawn-light-mixed.mp4`) each exceed 95 seconds. Checks sample original screenshots at 0, 5, 15, 19, 21, 25, 45, 62, 64, 65 and 90 seconds. They confirm change in the moving regions after the old 20-second boundary, stable title ink and a Liquid Glass widget receipt. These checks cannot quantify refraction, native control latency or the accessibility of every label.
- Home delivered 860 scene frames through 90.08 seconds during a build, or 9.54 presentations/s. A second run without the Xcode build delivered 572 frames through 90.02 seconds, or 6.34/s. EVA delivered 1,158 through 90.05 seconds, or 12.85/s. Shorter runs without recording delivered 9.36/s for Home and 4.76/s for EVA through the 21-second milestone. These are scene completions from a shared simulator host. The UI and video file have separate update rates. The 15 Hz ambient target was missed. Neither these runs nor isolated Metal timings identify the cause. Capture a device trace covering the UI thread, texture presentation, render server and GPU before tuning the adaptive thresholds.
- The first pass exposed truncated text on EVA's Models page. The shared status group measures the whole row and stacks values when needed. Four affected settings destinations were recaptured using the layout-only build, which has the same Metal and asset hashes. The gallery keeps the per-screen build identities. The signed preview contains the corrected layout.

### Automated checks

The [selected test results](test-results.json) include 16 unit tests and five UI tests. All 21 passed on the dedicated iPhone 16 simulator. The suite covers phase boundaries, transparency, power and thermal policy, card motion, interruption and history behavior, plus the interaction flows below.

| UI test | Observed behavior |
| --- | --- |
| Adaptive Depth navigation | Switched Home, Plan, EVA and Plan, opened the contextual assistant and returned to Plan with Depth selected |
| Compact controls | Scrolled and opened capture while preserving control placement |
| EVA composer | Focused above the keyboard and dock and exercised send behavior in the test workspace |
| EVA command draft | Exercised keyboard bar and command entry |
| First-run EVA | Reached the data-use sheet from Ready in the current onboarding flow |

The final accessibility-only change hides a redundant status icon at large text sizes. It was made after the test binaries were built. The signed arm64 preview, hash checks and simulator layout recheck include it. The 21-test result applies to the preceding test build. See the standard (`build/Next/models-final/settings-models-morning-light-mixed.png`) and accessibility XXXL (`build/Next/accessibility-final/settings-models-morning-light-mixed.png`) versions of EVA's Models screen. The 32-pair and 13-pair reviews cover the same renderer and distinct baselines. Neither gallery is an exhaustive interaction test.
