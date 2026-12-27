# Maximum Dynamic Type and Night

The first two comparisons are unedited, seeded iPhone 16 simulator captures at Accessibility XXXL.
The comparisons use the same portrait viewport, daypart, appearance, layout
and fixture. Select either image for the full 1179 × 2556 capture.

| Home at Morning, previous | Revised |
| --- | --- |
| [![The greeting touches the status area, the date breaks into four lines and the mode label splits.](home-before.png)](home-before.png) | [![The greeting clears the status area. The date fits on one line and Smart sits beside the capture controls.](home-after.png)](home-after.png) |

| Eva at Dawn, previous | Revised |
| --- | --- |
| [![The privacy lock and cloud card collide. The microphone extends beyond the composer.](eva-before.png)](eva-before.png) | [![The privacy lock has a separate row. The welcome and consent area scrolls above the reserved composer.](eva-after.png)](eva-after.png) |

## Opening and closing capture

This separate UI test uses the evening greeting. The test cycles through all
five roots, checks the vertical position of Close before and after opening,
closes the palette, verifies keyboard dismissal and reaches Plan's tools.

<img src="capture-open.png" width="393" alt="A large-text action list for Task, Journal, Note, Tracker and Mood, with a separate Close button directly above it.">

## Night in light appearance

The time of day and appearance can differ. These two regular-text captures
use the same Night plate, app appearance, layout and seed. The live task card
can change as the clock advances. Compare the Up next and Keep steady
headings, the Add a task row and the labels on the three signals.

| Before the Night adjustments | Revised |
| --- | --- |
| [![Dark ink is difficult to see over the mountains and lake.](night-before.png)](night-before.png) | [![Light section headings above controls backed with translucent paper.](night-after.png)](night-after.png) |

At Accessibility XXXL the Focus Now action can use the full card width.
The fixed 112 point limit previously split Start inside its capsule.

<img src="focus-night.png" width="393" alt="Start fits on one line at maximum text size, with the task, reason and heading above it.">

The [manifest](captures.json) includes hashes, sampled regions and build
identities. The night comparison starts from an intermediate build.

The [build and test record](../depth-review.md) identifies the simulator
workload and the remaining hardware checks.
