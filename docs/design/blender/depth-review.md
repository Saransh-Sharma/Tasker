# Adaptive Depth follow-up

This review continues the [original idle comparison](idle.md) on the same
artwork. Release still starts on Atmosphere when no preference is saved. Debug
starts on Depth. Existing choices and the Still and Atmosphere paths remain
available.

The [next development pass](eva-starters.md) adds draft protection and
per-frame evidence for long gaps. This page preserves the 2.3.0 results.

## Why the rendering measurements changed

Look & feel displays the live landscape twice. The 321 × 184 point sample and
393 × 852 point background previously competed for one timing file. An observed
482 × 276 sample could replace the full 590 × 1278 background. Each now has
separate receipts and a separate Metal history. The two views subscribe to one
window scheduler. A removed view leaves the scheduler, and removing its last
subscriber cancels the idle timer or display link.

Debug measurements start at the first successful completion on a particular
surface. A change in phase, appearance, viewport, display scale, placement or
inset creates a new session. Quality changes within the session increment a
counter. Marker writes are serialized. A delayed first write can no longer
replace a later milestone. The launch arguments that opt in to evidence remain
separate from normal use.

The full-detail size computation used to round a capped Plus-sized landscape to
608 × 1317, or 800,736 pixels. It now rounds down when necessary. The predicted
full size for 430 × 932 points at 3× is 607 × 1316. The smaller 430 × 932 render
seen on an earlier phone build is consistent with the reduced path. The old
sample lacks the data needed to identify the cause.

## Accessibility and interaction

The large-text Home greeting previously extended into the status area. The
header now reserves its natural height. Home and Track abbreviate the localized
date at accessibility sizes and give the context accessory its own space beside
the actions. A recording also showed the open capture palette covering its own
Close control. Tapping it launched New task. The palette now opens below the
header, with a scrollable action list for large text.

Eva keeps the composer above the dock. At accessibility sizes the threadless
welcome and cloud disclosure share one vertical scroll area. If a send is
waiting on consent, the disclosure comes first. The privacy badge can expand to
multiple lines, and the sharing menu retains its spoken label. Dictation and
send symbols stay within their touch targets. The text itself follows Dynamic
Type. Stable sheets use a tinted semantic background with an opaque fallback.

At large text sizes Eva moves the slash-command tip into the scrolling
welcome. The composer exposes the same hint to assistive technology.
The example prompts stack vertically. The native keyboard and composer
keep their reserved space.

The Night landscape remains dark below the old 290 point sky cutoff. Light
appearance used dark ink there, particularly on the left shore. Headings
drawn directly on that scene now use inverse ink throughout, including
Track sections. The Plan time ruler and More actions icon follow the same
rule. No heading has to observe its scroll position to choose ink. The
signal row and quick-log controls retain semantic backing over moving
reflections. Content inside cards keeps its own ink.

The first Night revision still let system glass switch to a dark backing
behind dark text. The final widget wash sits above the refractive layer,
behind both text and artwork. Its stronger Night tint in light appearance
leaves the moving lake visible. Native controls remain independent.

A 5th to 95th percentile luminance comparison in matched screen regions
illustrates the difference. Up next changed from 1.33 to 18.53, its two
lines of primary text from 1.29 to 10.68, Keep steady from 1.30 to 18.25
and Track's Care heading from 1.30 to 17.67. These ratios include edges,
anti-aliasing and scenery. They are visual diagnostics only. The manifest
gives each rectangle in points. Multiply by three to sample the PNG,
convert sRGB channels to linear light and use weights 0.2126, 0.7152 and
0.0722. Add 0.05 to each percentile before dividing high by low.

The inventory still contains five roots, 39 route cases, 13 settings destinations
and 181 presentation declarations. These categories overlap. A restoration
fixture with a missing record tests the unavailable state. The
[interaction matrix](interaction-matrix.md) describes the wider behavior to
check beyond automated route coverage.

See the [maximum-text gallery](large-text/README.md) for the matched Home and
Eva screenshots and the open palette. The initial desktop review compared eleven pairs
from the same iPhone 16 simulator. The comparison included eight regular-size
views and three at Accessibility XXXL. Date, history and live scheduling fields
can vary by launch. The fixtures use the app's real navigation and seeded data.
Five subsequent comparisons cover the roots at Night in light appearance.
Four compare the iPad at regular and maximum sizes. The [capture
manifest](large-text/captures.json) distinguishes the original build, the
intermediate builds used for these last two sets, the simulator test build,
the final standalone simulator build and the signed arm64 preview.

## iPad switcher and landscape

The iPad A16 simulator reproduced a failed Home to Plan tap twice.
The accessibility tree exposed the correct button. A temporary simulator
trace showed the touch reaching the navigation stack without the action
running. Adjusting stroke hit testing and stacking alone did not resolve it.
Moving the switcher outside the retained tabs let the same test activate
Plan, Track, Insights, Eva and Home in order. The layout reserves its
measured height inside each root. Detail paths keep their own navigation.
The temporary tracing was removed before the final build.

The wide landscape originally faded at the sides while the moving cloud
strip stopped abruptly at the edge of the portrait artwork. The layer mask
now covers the sky and landscape together. The fallback cloud and light
layers also use the edge fade. The iPhone portrait path needs no side mask.
In the 1640 × 2360 maximum-size Eva captures we compared adjacent RGB
pixels across the stage edges at x = 300 and 1340, rows 48 through 279.
The average absolute channel difference fell from 8.37 to 0.65 on the left
and 10.50 to 0.61 on the right, on a 0–255 scale. This measures a specific
vertical discontinuity in the stills.

## Build and verification

The wide-layout revision `1e08c6a` and widget revision `576bd47` used the
LifeBoard workspace, Xcode 26.6, Debug
configuration and ReleaseQualification test plan. The main simulator ran iOS
26.5 at 393 × 852 points. Its boot log reported a migration failure, followed
by successful installs, app launches and XCTest runs. The test simulator was not erased. Temporary simulators created for the size checks were removed after use.
The earlier UI bundles report 2.2.1 (6).
Version commit `aaf38ea` updates both build configurations.
The standalone
simulator, new preview and both iOS extensions report 2.3.0 (8). The new signed arm64 preview
passed a strict deep signature check. Its Metal library and catalog match the
previous signed preview. The original preview remains separate.

- 146 selected unit tests passed in one run. The initial automatic-activation
  fixture could wait forever for an unconfirmed cloud bootstrap. It now checks
  refusal first and supplies a restricted grant to an in-memory fake. The
  background unload test had checked completion after a fixed 90 ms sleep.
  It now waits for the callback, bounds the wait and verifies both reason
  and minimum delay.
- 20 distinct UI tests passed across the main simulator runs. They cover root
  navigation, drag dismissal, composer drafts, help and history, task and
  habit content, filing and undo, and onboarding. The unsigned simulator build
  lacked App Group access for the pending Inbox fixture. With local simulator
  signing, interruption, restoration, filing and undo passed. The first
  palette revision placed the list above the header. The regression test
  caught it and passed after positioning the list from measured header bounds.
- Nine UI reruns at `1e08c6a` include the original five and the largest-size
  header, capture and composer checks plus Plan block creation and undo.
  On the third-generation iPhone SE simulator, the maximum-text header and
  privacy menu, compact-height composer clearance and phone rotation
  restriction passed. That run predates the final wide layout and contrast
  edits. The [test list](depth-tests.json) separates repeats.
- During the widget recheck five of six passed. A recording showed Close
  highlighting without leaving Eva, while Xcode was also archiving. That
  does not establish the cause. Revision `710a214` places the full 44 point
  hit area inside the button label and removes the 112 point width limit
  that split Start at maximum text size. All seven selected UI tests passed
  on the resulting 2.3.0 (8) test build, including the original five.
  The unchanged navigation test then passed twice more after compilation
  finished. Each separate session opened the Plan sheet, dismissed Eva
  with the keyboard visible and verified the Plan header and Depth policy.
  We reinstalled and verified the standalone build before measuring.
- The maximum-text mirrored fixtures put the leading controls and composer
  on the opposite side. They used English copy. A separate Arabic-locale
  run exercised calendar and date formatting. Full localization, split view
  and spoken VoiceOver operation remain open. Reduce Motion resolved to the
  static composite on Home and Eva. Explicit GPU disablement retained the
  enhanced composite. Reduce Transparency and increased contrast were
  reviewed separately, including the quick-log controls.
- Ten offline tests cover acceptance boundaries, malformed or mixed sessions,
  pressure changes, incorrect dimensions, short samples and a single slow window. The
  original 61 captures still pass the historical verifier settings.
- The Watch scheme rejected its destination because the platform was
  unavailable. Both Watch app and complication sources compiled and linked as
  arm64 executables against the installed watchOS 26.5 SDK. This check leaves
  packaging, installation and use on a Watch open.
- Asset checks passed for 444 runtime files, 88 lighting datasets, 78 aligned
  shade pairs, 60 transparent studio pairs, 125 source image dimensions and
  alpha masks, and 214 animation frames. Texture reuse, purge, eviction,
  readback and all 36 offscreen Metal cases passed. No Blender master, shader
  or exported illustration changed.
- The UI token, premium UI, launch, file-size, keyboard exit, platform parity,
  accessibility identifier and localization checks passed. Three repository
  checks reproduce existing base issues. The workspace and project have
  competing lockfiles, the HomeCards and Eva Conversation directories exceed
  their limits, and six frozen contract digests differ. The snapshots,
  package pins and limits are unchanged.

### CI checks

SwiftLint 0.65.1 reported 58 findings against the old exact count of 70.
We ran the same rules on the Swift sources at \`27fd568\` and found 53.
The five additional matches are conversions from SwiftUI colors for the
cloud fill, halo, highlight, stars and flock in the original renderer.
The separate token guard checks new literal constructors and passes.
We tightened the recorded counts from 19/32/19 to 17/23/18 for fonts,
shadows and UIKit color calls. The rules and their scope are unchanged.

The iOS workflow stops at the existing project and workspace lockfile
conflict. The EVA Cloud workflow fails its high-severity dependency audit.
No dependency, lockfile or cloud deployment changed in this pass.

## Longer simulator measurements

Version 2.3.0 (8) used the standalone Debug app from `710a214` on the
iOS 26.5 iPhone 16 Simulator. The camera was 393 × 852 points and the
Metal background was 590 × 1278. The [measurements](depth-results.json)
include the per-screen windows, phase, placement, size, costs, rejected runs,
repeat results and the binary, shader and catalog hashes. The previous
build and this build share the same shader and catalog. These timings count
completions observed on the main thread. Only the [phone check](#first-phone-check)
measures physical presentation.

We extended the original 506 measured seconds to **1,613 seconds**. Eleven
launches used a 90 second marker and 50 used 21 seconds. The two durations
yield 83 and 14 measured seconds respectively. We skipped startup and
the initial interaction interval, and left one second at the end for
pending presentations. The mean includes the final partial interval.
We required 20 fps on average and 100 frames in every complete five-second
window, with no gap above 100 ms, no lost detail and the intended scene.
The simulator ran without recording or screenshots during timing.

**First pass.** 49 of 61 routes passed. The run produced 32,312 frames across 276 full
windows and the remaining partial intervals. No frame used reduced detail. The renderer replaced 3,493 waiting
poses. Even the largest per-screen GPU p95 was only 0.209 ms. Long waits
for a drawable accompanied large gaps, but the two maxima may describe
different frames. Capture's 830 ms gap exceeds the longest recorded drawable
wait by a wide margin. Its run also spanned the opening of Simulator's
window. We cannot attribute that entire gap to waiting for a drawable.

Each row below covers 83 measured seconds. Gaps, GPU p95 and maximum
drawable wait are milliseconds. CPU is percent of a single host core.
Replacements count a newer pose superseding a queued one.

| Screen | Mean fps | Lowest 5 s | Gap p95 | Peak gap | GPU p95 | CPU % | Peak wait | Replaced |
|---|---:|---:|---:|---:|---:|---:|---:|---:|
| Home | 14.59 | 10.2 | 116.305 | 198.407 | 0.162 | 3.640 | 157.100 | 632 |
| Eva | 20.27 | 12.4 | 85.707 | 170.668 | 0.170 | 3.918 | 168.392 | 163 |
| Eva history | 14.46 | 11.6 | 117.636 | 190.916 | 0.166 | 4.934 | 175.359 | 643 |
| Look & feel | 10.49 | 8.6 | 181.967 | 220.852 | 0.143 | 3.832 | 208.404 | 975 |
| Eva settings | 20.73 | 16.0 | 85.969 | 180.691 | 0.186 | 10.766 | 142.389 | 118 |
| Quick capture | 10.98 | 6.0 | 169.917 | 830.314 | 0.135 | 6.014 | 241.678 | 904 |
| Plan | 22.22 | 22.2 | 54.277 | 89.278 | 0.182 | 10.117 | 58.543 | 0 |
| Track | 22.22 | 22.0 | 55.024 | 86.916 | 0.186 | 3.454 | 72.043 | 1 |
| Insights | 22.22 | 22.0 | 53.506 | 64.405 | 0.193 | 3.794 | 1.674 | 0 |
| Care | 22.12 | 21.6 | 60.722 | 192.968 | 0.189 | 3.818 | 78.771 | 6 |
| Plan day | 22.22 | 22.0 | 55.637 | 112.070 | 0.189 | 12.141 | 59.794 | 0 |

The first six trials started with Simulator running without its window.
We opened the window during Capture. The next five long runs all averaged
over 22 fps. Care and Plan day still failed the maximum-gap limit.
Look & feel's separate inset used 482 × 276, averaged 10.64 fps and had a
231.220 ms maximum gap. Its pattern closely followed the background,
including 43 frames in the weakest complete window. We did not substitute
the inset for the screen or count it as a separate route.

### Matched controls

The Mac reported 100% GPU utilization even with LifeBoard terminated.
In two consecutive five-second samples with the app stopped, changes in
the driver’s accumulated GPU time attributed about 82% of wall time to
WindowServer. These are host diagnostics from the IORegistry. They do
not estimate phone battery use. We did not close other apps or change
power settings.

We installed the preserved simulator build 6 and then reinstalled build 8.
Each used the same camera, mixed fixture, phase and appearance. Build 6 ran
Home then Eva. Build 8 ran Eva then Home. Both matched their respective
manifests. Each control covers 14 measured seconds with the simulator
window open.

| Screen | Build | Mean fps | Lowest 5 s | Gap p95 | Peak gap | GPU p95 | CPU % | Peak wait | Replaced |
|---|---:|---:|---:|---:|---:|---:|---:|---:|---:|
| Home | 6 | 18.71 | 18.6 | 85.395 | 116.788 | 0.173 | 4.990 | 106.917 | 49 |
| Home | 8 | 18.00 | 17.6 | 89.093 | 106.125 | 0.181 | 4.092 | 92.815 | 58 |
| Eva | 6 | 22.21 | 22.2 | 54.835 | 74.495 | 0.181 | 4.367 | 20.571 | 0 |
| Eva | 8 | 22.21 | 22.0 | 54.120 | 93.202 | 0.181 | 4.031 | 49.536 | 0 |

Both builds missed on Home and passed on Eva. This comparison shows that
the previous build is also susceptible. A single pair under load does
not resolve the performance difference between builds.

### Repeat trials

We switched the simulator window into full screen during Movement, the
twelfth of the 50 shorter fixtures. Movement missed by 4.596 ms. All 38
short trials started after the switch passed, with a minimum mean of 22.14
fps, a lowest complete window of 22.0 fps and a largest gap of 76.488 ms.
The host GPU still reported high utilization. Foreground visibility,
compositing and background load can all vary. There is no isolated causal
estimate here. We kept the artwork, timer, texture quality and thresholds
unchanged.

Fresh launches repeated each of the 12 misses once, with the same durations
and settings. Eleven passed. All 12 met the average and five-second floor
with zero reduced frames and zero waiting poses replaced. The Look & feel
inset recovered to 22.22 fps with an 80.107 ms peak gap. Rows without a
duration cover 83 measured seconds.

Eva had a 121.851 ms gap despite 22.22 fps overall, a 35.303 ms maximum
drawable wait and a GPU p95 of 0.176 ms. The main-thread observation
combines timer scheduling, drawable acquisition, encoding, GPU execution
and delivery of completion. The summary cannot assign that gap to one
stage. This remains a failed run. We did not raise the clock or remove
effects to compensate.

| Screen | Mean fps | Lowest 5 s | Gap p95 | Peak gap | GPU p95 | CPU % | Peak wait | Replaced |
|---|---:|---:|---:|---:|---:|---:|---:|---:|
| Home | 22.22 | 22.0 | 59.109 | 72.239 | 0.167 | 3.987 | 4.979 | 0 |
| Eva | 22.22 | 22.0 | 58.462 | 121.851 | 0.176 | 4.015 | 35.303 | 0 |
| Eva history | 22.22 | 22.2 | 56.605 | 96.504 | 0.159 | 4.755 | 58.289 | 0 |
| Look & feel | 22.22 | 22.2 | 58.289 | 71.359 | 0.177 | 4.698 | 0.245 | 0 |
| Eva settings | 22.23 | 22.2 | 60.398 | 78.016 | 0.183 | 3.992 | 8.752 | 0 |
| Quick capture | 22.23 | 22.0 | 56.040 | 66.559 | 0.159 | 3.666 | 8.259 | 0 |
| Care | 22.22 | 22.2 | 60.187 | 75.667 | 0.183 | 3.623 | 19.147 | 0 |
| Plan day | 22.23 | 22.0 | 59.432 | 80.154 | 0.172 | 11.174 | 15.285 | 0 |
| Body (14 s) | 22.21 | 22.2 | 58.878 | 70.651 | 0.167 | 3.246 | 0.129 | 0 |
| Goals (14 s) | 22.21 | 22.2 | 58.330 | 68.096 | 0.177 | 3.389 | 13.088 | 0 |
| Movement (14 s) | 22.21 | 22.2 | 59.082 | 66.689 | 0.182 | 3.506 | 9.509 | 0 |
| Model settings (14 s) | 22.21 | 22.2 | 60.338 | 70.220 | 0.180 | 4.125 | 4.120 | 0 |

### Eva follow-up

A further unrecorded 90-second Eva check averaged 22.20 fps and never
dropped below 22.0 fps in a five-second window. A 132.481 ms gap still
exceeded the limit. The longest drawable wait was 22.738 ms, GPU p95
was 0.177 ms and no pose was replaced. The probe does not timestamp
individual stalls. It would be unsafe to assume that a higher timer rate
or lower resolution would fix these outliers.

A separate attempt to attach Time Profiler yielded no usable trace.
We stopped the stalled recorder. The concurrent 122.931 ms peak is
excluded from the unrecorded results. A later 70-second process sample
found the main thread in its run loop's Mach message wait in 16,976 of
17,374 samples. That aggregate cannot identify the cause of a specific
gap. Further investigation needs a correlated device trace of the timer,
drawable wait, command completion, presentation and main-thread work in
the same interval. The full device gate remains open.

### Visible motion and fallbacks

We recorded Home and Eva apart from the idle trials. The first set showed
motion but failed the timestamp ordering check on Eva. Four of 266 samples
were excluded, above the one percent limit. A fresh pair of 26-second
recordings passed with the same validation rules. At 19, 21 and 25 seconds
the flock, celestial disc and lake changed in both scenes. The sampled
dark title pixels stayed registered.

The [water-pixel check](depth-visible.json) found 21.2–22.2 changes per
second for Eva and 22.2–22.4 for Home across four five-second bins at the
0.5 luminance threshold. It excluded three samples on Home and none on
Eva. The estimate depends on the codec and threshold. At 0.75 the Home
values ranged from 6.6 to 14.6. These counts describe visible differences
in one small patch of water.

On the same binary, forcing the GPU off yielded the enhanced composite
on Home, Eva and Look & feel. Reduce Motion yielded the static composite
on all three. Neither check produced a new Metal frame receipt.

### Preliminary measurements

One preliminary 21 second Look & feel trial failed on a development build.
The full surface averaged 19.50 fps and its slower five-second window had
95 frames. Its maximum gap was 120.221 ms, maximum drawable wait 117.971 ms,
GPU p95 0.147 ms and 39 waiting poses were replaced. The inset also missed
with 97 frames in its weaker window, a 120.259 ms maximum gap and 117.896 ms
maximum drawable wait. The longest stalls suggest drawable availability.
These maxima can occur on different frames. Host load varied substantially
while running fresh simulators. Both observations are retained separately
from the final sweep.

## Release archive

The production arm64 [archive manifest](release-2.3.0.json) records the
app and both embedded iOS extensions. The app target's whole-module
compilation included the two final control fixes from `710a214`. App,
share extension and widget use 2.3.0 (8). The archive contains the production
Eva configuration, App Attest entitlement, privacy manifests and dSYM.
All three signatures passed local verification. Xcode's App Store validation
succeeded with a future SDK warning for April 2027. This is the existing
iOS scheme. The Watch target is separate.

### App Review

Xcode uploaded version 2.3.0 (8) on 27 December 2026. App Store Connect
processed the build. After associating it with the version and adding test
instructions, we submitted one item. Apple showed **Waiting for Review**.
The version uses manual release after approval. The production default remains Atmosphere.

## App Store update

The view changes with your day. From the first light on the mountains to moonlight on the lake, a new landscape connects Home, Plan, Track, Insights, and Eva.

• Choose Still, Atmosphere, or Depth in Settings → Look & feel → Visual detail. Depth adds moving reflections and shifting light.
• Home and Track are easier to read at larger text sizes, and quick capture stays within reach.
• Eva’s welcome screen, privacy controls, and message field now make better use of small screens.
• Switching between sections on iPad is more reliable.

## First phone check

On 27 December 2026 we verified the signed Debug 2.3.0 (8) preview, installed
it in place on the paired iPhone 15 Plus running iOS 27.2.1 and opened Home.
The app listing query returned no matching rows. The installation URL matched
the running executable's directory. The launch and process identifiers
matched the three fresh receipts. The temporary Depth launch bypassed
onboarding and left saved detail intact. We did not seed, reset or record
the phone screen.

The first receipt set showed the Night landscape in light appearance,
a native Liquid Glass widget and Metal drawing at **607 × 1316** from a
430 × 932 point viewport at 3×. This is the predicted full size, 798,812
pixels within the 800,000 pixel budget. The earlier 430 × 932 result
remains unexplained.

| Home, 12 s marker | Measured value |
|---|---:|
| Presented frames in seconds 6–11 | 129 |
| Mean and only five-second window | 25.8 fps |
| Presentation gap, p95 / maximum | 49.944 / 66.584 ms |
| GPU p95 / maximum drawable wait | 10.794 / 0.446 ms |
| Process CPU | 37.685% of one core |
| Replaced poses / reduced frames / detail changes | 0 / 0 / 0 |

The [short sample](phone-home-2.3.0.json) fails the 90-second requirement.
A later read showed a different screen and no matching active process.
No continuous idle claim follows from these five seconds. The GPU tail
exceeded 8 ms, but the receipt does not establish eight slow frames in
a twelve-frame window. Low Power Mode was off and the reported thermal
state was nominal at the marker. Brightness and battery cost were not
measured. This was a wired development run. We still need fresh,
uninterrupted Home and Eva runs and a separate visual check.

## Hardware runbook

1. Confirm the intended phone is connected and unlocked. Verify the local
   preview manifest and deep signature. Install over the app in place. Never
   use the simulator fixture runner on personal data. Do not change stored
   rendering preferences, consent, sign-in or models.
2. Launch with the temporary Debug Depth override. Record the launch time,
   current process identifier, OS, brightness, power and starting thermal state.
   Wait at least 90 seconds on Home, then repeat from a fresh launch on Eva.
   Navigate to Eva before starting its wait. Use separate runs for recording
   and profiling. No real prompts or cloud requests are required.
3. Copy the three anonymous cache receipts for frames, glass and rendering
   into an empty local folder per run. Verify the current process is still
   running. Supply the observed phase asset and intended screen independently
   to the offline validator.

```sh
python3 scripts/scene_art/verify_device.py "$RECEIPTS" \
  --scene "$SCENE" --asset "$EXPECTED_ASSET" --started "$START_EPOCH" --pid "$APP_PID"
```

Only nonzero drawable presentation timestamps on hardware can qualify.
A simulator completion receipt, mismatched launch, interrupted run, wrong
screen, inset, non-Metal path, quality change or missing milestone fails
validation. Keep failed trials separately. Retain only anonymous measurement
summaries for publication. The verifier emits a diagnostic JSON summary
for a matched 12, 21 or 65 second milestone and exits unsuccessfully.
Only the full 90 second milestone can pass. Save intermediate receipts
separately before changing screens. A later surface can replace them.

Before changing the default, compare three cold and three warm trials per main
workload. Measure unplugged energy and thermals against the verified preceding
build, Atmosphere and the reduced path. Check foreground recovery, power and
comfort transitions, memory pressure, interactive back cancellation, drag and
drop, keyboard and sheet detents. Measure gesture hitch time against 5 ms/s,
and fixed-model local Eva first-token latency and throughput against the 5%
regression budget. Use synthetic replay. Verify VoiceOver and installed
extension and Watch behavior separately.
