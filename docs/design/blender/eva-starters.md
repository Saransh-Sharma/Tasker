# Eva starters and scenic frame timing

This pass follows the [2.3.0 submission](depth-review.md). The submitted
archive and the earlier iPhone installation predate these changes.

## Make the next message a choice

Selecting a suggestion could clear unfinished text or a project command
and start generation. Now **Keep draft** preserves the text and command.
**Replace draft** puts the suggestion in the composer with the keyboard
ready for editing. Sending is a separate action. A choice expires if the
thread, text or command changes. A pending Cloud send or active generation
blocks the action. An empty field retains the usual one-tap send and consent
checks.

The examples now sit on paper. A raised symbol and stronger title distinguish
the task from the proposed message. The list snaps to each example. Cards
take 82% of the available scroll width up to 320 points, leaving room for
the next symbol. At accessibility sizes they stack in the existing welcome
scroll view. Each button exposes the full proposed message and a hint
that changes when there is a draft. The guide, privacy control, composer
and dock retain their materials.

| Previous Night, dark appearance | New Night, dark appearance |
|---|---|
| <img src="eva-starters/before.png" alt="The first two examples both use translucent glass over the lake" width="300"> | <img src="eva-starters/after.png" alt="The indigo paper example shows its full question. The second symbol is visible at the edge." width="300"> |

These are uncropped seeded iPhone 16 simulator screens with a 590 × 1278
Metal surface. The [results](eva-starters/results.json) identify both binaries
and the original images. We also compared Dawn, Night in light appearance,
a mirrored layout with English text and the initial Accessibility XXXL view.
The Home control showed a different time-dependent task action between
launches so it is unsuitable for a pixel comparison. Reduce Motion selected
a static composite. Reduce Transparency kept Metal.

## Measure the two frames around the gap

The prior Eva runs contained 121.851 and 132.481 ms gaps. A peak drawable
wait from another frame cannot explain a particular gap. Each measured
surface in Debug now numbers submitted frames and retains bounded timing
records. The probe pairs the actual endpoints of the largest gap, even
when presentation handlers arrive out of order. A boundary gap has no
pair. Older samples remain valid without these optional fields.

The fields in `peakUs.before` and `peakUs.after` use integer microseconds
relative to the measured window, which starts six seconds after the first
completion. The difference between the two point timestamps equals the
gap within rounding.

| Field | Event |
|---|---|
| offered | The main actor hands a pose to the renderer. |
| requested, acquired | The render queue enters and leaves the drawable request. |
| encoded | The render pass has been encoded and presentation scheduled. |
| callback | The command buffer completion handler runs. |
| observed | The main actor processes the completion. |
| point | The simulator uses observed. A device uses the actual drawable presentation time. |
| gpuDuration | GPU execution time. It overlaps the command interval and must not be added again. |

For each endpoint subtract offered from point. The change in this duration
plus the interval between offers accounts for the gap. A large interval
between offers can include scheduling delays or replaced waiting poses.
The [decoder](../../../scripts/scene_art/scene_timing.py) checks ordering,
bounds and agreement with the maximum. Release collects no extra timestamps.

## Scoped simulator results

The standalone Debug app ran on iOS 26.5 without recording. All eight routes
passed on the first sweep. The 90-second markers cover 83 seconds each.
Each 21-second marker covers 14 seconds. In total there were 5,555 frames
over 250 seconds and 44 complete five-second bins. There were no reduced
frames, quality changes or replacements. The catalog and Metal library match
the prior standalone build.

The floor is 20 fps overall and 100 frames in every complete five-second
bin. No gap including either edge may exceed 100 ms. Gap, wait and GPU
values are milliseconds. CPU is percent of one simulator host core. See
the [previous review](depth-review.md) for the earlier 61-route sweep.

| Scene | Seconds | FPS | Lowest 5 s | Gap p95 | Peak gap | GPU p95 | CPU % | Peak drawable wait |
|---|---:|---:|---:|---:|---:|---:|---:|---:|
| Eva, Dawn | 83 | 22.22 | 22.2 | 51.575 | 83.075 | 0.130 | 3.506 | 7.922 |
| Home, Morning | 83 | 22.23 | 22.2 | 51.921 | 63.111 | 0.137 | 3.713 | 26.119 |
| Eva history, Night | 14 | 22.21 | 22.2 | 52.440 | 60.037 | 0.145 | 4.903 | 17.045 |
| Eva settings | 14 | 22.21 | 22.2 | 53.852 | 62.377 | 0.139 | 3.328 | 0.130 |
| Track | 14 | 22.21 | 22.2 | 51.670 | 60.013 | 0.122 | 3.028 | 0.104 |
| Plan | 14 | 22.21 | 22.2 | 53.070 | 74.116 | 0.113 | 7.745 | 0.081 |
| Insights | 14 | 22.21 | 22.2 | 54.546 | 60.652 | 0.132 | 3.227 | 0.097 |
| Care | 14 | 22.21 | 22.2 | 51.794 | 57.201 | 0.146 | 3.443 | 0.190 |

The offers around Eva's peak were 83.044 ms apart. The following frame
waited 0.019 ms for a drawable. Delivery time grew from 1.333 to 1.364 ms,
accounting for the remaining 0.031 ms. The delay precedes submission.
The window's idle driver schedules a main-queue timer every 45 ms.
This trace cannot separate timer delivery from other work on that queue.

Home's longest drawable wait of 26.119 ms occurred elsewhere. At the
63.111 ms peak, the second frame waited 3.624 ms. Offers were 46.239 ms
apart and encoding to callback grew from 2.565 to 15.822 ms. The second
frame's GPU duration was 0.102 ms.

### A failed repeat on Eva

A fresh Eva launch with the same binary, phase and settings **failed**.
There were 1,843 frames in 83 seconds, 22.20 fps overall, 22.0 fps in the
weakest bin and a 52.304 ms p95 gap. The peak was **148.341 ms**.
GPU p95 was 0.131 ms, CPU 3.585% and peak drawable wait 0.540 ms.
No waiting poses were replaced or detail reduced.

| Interval in ms | Before the gap | After the gap |
|---|---:|---:|
| Offered to drawable request | 0.030 | 0.036 |
| Drawable acquisition | 0.029 | 0.036 |
| Acquired to encoded | 0.070 | 0.100 |
| Encoded to callback | 1.272 | 8.227 |
| Callback to main observation | 0.023 | **96.903** |
| GPU duration, overlapping | 0.095 | 0.113 |

This time offers were 44.462 ms apart. The additional time was mostly
between callback and main observation about 84.6 seconds after the first
completion. The renderer can release its mailbox before UIKit receives
the result. The 96.903 ms interval includes the probe lock, status and
mailbox bookkeeping before the main actor task is enqueued. It cannot
alone establish a blocked UI thread or missed physical refresh.

Next, split callback entry, mailbox completion, enqueue and main-actor
entry. Correlate a repeat with the main run loop and drawable presentation
on device. Preserve the original completion gate. These observations do
not justify increasing the clock, reducing quality, claiming energy savings
or changing the Release default from Atmosphere.

## Motion checks

Separate 26-second recordings show the flock, celestial disc and lake
changing on Home and Eva between samples at 19, 21 and 25 seconds. All
sampled dark title interiors stayed registered. At a 0.5 luminance-change
threshold the water crop showed 22.2–23.0 changes/s on Eva and 22.6–23.2
on Home in four five-second bins. Four Eva samples and no Home samples
were excluded. At 0.75 the Home range fell to 12.4–21.2. This estimate
depends on the codec and threshold and is separate from Metal timing.

## Interaction checks

151 selected unit tests and nine UI tests passed on the iPhone 16 simulator.
They cover draft replacement and cancellation, command and thread changes,
prompt order and labels, keyboard and dock clearance, privacy, onboarding
disclosure, the guide, navigation back to Plan and the timing probe.
Thirteen Python checks passed, including malformed and legacy timing pairs.
The signed arm64 Debug preview and both embedded extensions passed local
signature verification. The preview has separate hashes in the results.

The first accessibility scrolling test dragged from the narrow space just
above the composer. Video showed that the page never moved. Starting
inside the reading area instead let the test position each button, verify
both complete accessibility labels and check that both could be tapped.
These are captures from that separate UI test at Accessibility XXXL.

| First example | Second example after scrolling |
|---|---|
| <img src="eva-starters/day.png" alt="How is my day, with the full question above the composer" width="300"> | <img src="eva-starters/plan.png" alt="Plan today with its full multi-line message above the composer" width="300"> |

The [results file](eva-starters/results.json) lists individual tests, the
eight first-pass rows, one repeat, frame traces and visible-motion samples.
This is a focused selection. The earlier 61-route sweep and partial iPhone
run belong to the previous product. Manual VoiceOver, live device pacing,
unplugged energy, heat and model throughput still need verification.
