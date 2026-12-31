# LifeBoard 2.4 review

**Release candidate 2.4.0 (10) · 31 December 2026**

This is the review plan for the iOS candidate. The [delivery log](waves-4-5-delivery.md) records earlier runs. A simulator pass cannot establish App Store availability or hardware behavior.

## What changed in review

| Area | What could go wrong | What to verify |
|---|---|---|
| Capture | After tapping #, a new tag could be inserted ahead of the draft. | Write “milk”, tap # and type “errands”. The saved text reads “milk #errands”. Return saves once. A paste with a newline keeps its paste behavior. |
| Eva | Tests could measure the tab behind Eva instead of the sheet on screen. | Open the default sheet, type, open More and dismiss the keyboard. The composer stays in reach. Verify the optional docked view separately at the largest text size. |
| Calendar | An early assertion could pass or fail depending on how fast events arrived. | Start with a real result in the fixture, prune a stale source, then clear the last source. Check for old titles in Home, Morning and Plan. An empty selection must stay quiet. |
| Habits | Undo could affect a new tap, an existing check-in or the wrong day. | Tap near midnight and undo after midnight. Reload the widget between two taps and try the old control. A delayed save and its Undo must remain in order. An unreadable queue must survive another tap. |
| Journal | A slow system search service could stall tests of unrelated edits. | Check that the test double receives the cleanup requests. On a device with an older install, confirm that private text stays out of search and deleting a day still supports Undo. |

## What to improve next

1. **Follow one task beyond Home.** Carry the task title, time and progress through Plan, Focus and detail. Keep one primary action visible while the keyboard is up. Returning should restore the same row and scroll position. Use the [screen-by-screen brief](beyond-home.md) before extending this pass to Track, Journal, Eva, settings and recovery screens.
2. **Test the boundaries between days.** Try a time zone change with a timed deadline, an old Someday task and a pending widget action. Confirm that the day shown in Morning agrees with the source record. Test an interrupted save across app and extension launches.
3. **Measure depth on a physical device.** Record cold launch, frame pacing, heat and battery while switching dayparts, opening the keyboard and returning from Focus. Check low power, Reduce Motion and Increase Contrast. Keep the text readable at the brightest part of the scene. Avoid adding more motion before measuring this.
4. **Check accessibility by touch.** Walk a busy day with VoiceOver on iPhone and iPad. Read the timeline in order without scrubbing, expand deadlines, close a sheet and check where focus lands. Exercise real speech, Health permissions and the installed Watch separately.
5. **Test upgrades with consented data.** Back up first. Upgrade an older installation and compare task dates, habit history and Journal audio across two iCloud devices. Keep remote deletion unavailable while recovery remains unverified.
6. **Make build failures easier to diagnose.** Point the legacy Xcode Cloud workflow at `LifeBoard.xcworkspace`. Keep first-attempt UI timings and distinguish a simulator idle timeout from a product assertion. Compare archive size with the previous release and measure the largest scene assets before reducing visual quality.
7. **Check glass in real screen captures.** SwiftUI’s offscreen `ImageRenderer` warned that it could not flatten `ScenicGlassRim` during Home card tests. Keep the layout assertions and compare the native window in both appearances before judging the border. A passing size check cannot establish how it looks.

## Release checks

Review [#95](https://github.com/Saransh-Sharma/Tasker/pull/95), [#96](https://github.com/Saransh-Sharma/Tasker/pull/96) and [#97](https://github.com/Saransh-Sharma/Tasker/pull/97) as a set. Check the final tree against master. Run the keyboard suite together and replay the journeys and native audits on one simulator. Verify the archive identifiers, signatures, privacy manifest and version numbers for the app and its extensions. Match the build in App Store Connect before submitting. Keep upload, review and public release as separate milestones.

## Findings from the release rehearsal

- At 6 am the free-time caption was measured against a ten-hour slot. Four appearances failed contrast. The caption now has a separate background and a larger weight, while the interval keeps its range and tap action. All five Plan configurations passed together after the repair.
- The native audit intermittently reported partial Dynamic Type support for the Plan title. The measured height was 26.3 points at standard size and 67 at maximum. The same five checks passed again without a title change. Check the title on hardware and keep every native finding visible.
- A fast swipe at the largest text size could move All habits from below the dock to 480 points above the screen. The test now uses short controlled drags. Three consecutive runs passed. The calendar access, dismissal and recovery cases also passed three consecutive runs each.
- The capture test now chooses a weekday three days away. It previously expected “Fri” on Thursday, when the app correctly said “Tomorrow”. The day view test uses the real drawer edge to find a visible free slot. Both checks passed in the morning.
- The root npm audit passed after patching js-yaml and ws. The separate teaser film tools still need a dependency update. The release build also reported compiler warnings about deprecated surfaces and actor isolation. Triage those before a major SDK upgrade.
