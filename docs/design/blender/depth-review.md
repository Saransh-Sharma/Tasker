# Adaptive Depth follow-up

This review continues the [original idle comparison](idle.md) on the same
artwork. Release still starts on Atmosphere when no preference is saved. Debug
starts on Depth. Existing choices and the Still and Atmosphere paths remain
available.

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

## Measurement caveats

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
