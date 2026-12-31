# LifeBoard delivery checklist

Starting point 5f1373b4 • one reusable test device • synthetic fixtures

- [x] Inspect draft, validate scope, build app and tests before edits
- [x] Record baseline tests, guardrails and native screens
- [x] Close trust gaps in calendar visibility, data handling and destructive settings
- [x] Integrate discovery limits, independent Home stacks and accessible scene palettes
- [x] Integrate Morning, Night, Now, Week, and Catch-up with navigation and speech
- [x] Implement capacity explanations, plan previews, Focus recovery and the new shortcut actions
- [x] Run the complete 21-journey replay on a single iPhone simulator
- [x] Freeze, register, compile, run tests and inspect each appearance and large text
- [x] Resolve all remaining native audit findings before promotion
- [x] Capture final gallery, record outstanding device and release gates

## Release candidate 2.4.0 (10) · 31 December 2026

- [Review findings and next steps](lifeboard-2.4-review.md) cover the widget, Journal, calendar and keyboard fixes through `f5dba87b`. The brief for [every screen beyond Home](beyond-home.md) remains the next design project.
- All 10 keyboard cases passed together on one iPhone 17 simulator in 393 seconds with no retries. The earlier run was interrupted after repeated animation timeouts in the Home keyboard case. The successful run logged one 60-second wait for app animations when opening a task while typing. Keep tracking that delay.
- The unit plan ran 4,076 XCTest cases with five skips and 11 Swift Testing cases. That gives 4,082 passes and no failures. The three Journal and mood tests that previously timed out each completed in under 0.2 seconds.
- All 16 repository checks passed. The SwiftLint baseline accepted 52 existing errors. The documentation check passed for 47 living documents. These are local results. The links below track hosted runs separately.

## Earlier review at 20a08223

- PR [#96](https://github.com/Saransh-Sharma/Tasker/pull/96) isolates calendar selection. PR [#97](https://github.com/Saransh-Sharma/Tasker/pull/97) includes those changes. Both target master.
- The build now has one owner for template task queries. Calendar tests establish an upcoming event before clearing the selection. Home waits for its saved day status and saves the return from Done. Habit details scroll clear of the dock. Plan improves the current minute, duration units and heading.
- Local results were 4,076 passing unit tests and five existing skips, 21 journeys plus five focused checks in one run, and 16 repository checks. A combined audit flagged the Plan heading. The next run measured 26.3 points at standard type and 67 points at maximum type. All 20 native audits passed together with no issue filters.
- The separate GitHub keyboard suite at that revision failed five tests. The follow-up separated the default Eva sheet from the docked fallback and checked header gestures, Return, keyboard withdrawal and the caret after inserting a tag. An iPhone screenshot pass alone does not verify these interactions.
- The [next design pass](beyond-home.md) covers every non-Home destination. Preserve immersive Home as a visual and behavioral reference.

## What to try

1. Open Morning on a day with at least three timed busy events. Scrub the strip along its left edge. Tap the strip for the full list, then return to your previous reading position. Try the same day with two events and with no calendars selected.
2. Find a timed Someday deadline. On Home, switch the recommended task without moving the deadline stack. Open the deadline, plan it today and undo. Its deadline should survive both operations. Morning still lists a planned deadline once under Deadlines.
3. In Morning, switch tracking sections among automatic, pinned and hidden. Journal shows activity by day. Calories needs an authorized source. A new habit has no history before its first eligible day.
4. Finish a Focus session without completing the task. An ordinary note stays in Focus. Choosing Show as next step makes that session's note available on Home. Completing the task clears the link.
5. Preview a change in Make It Fit. Change a competing commitment before saving. Confirm that stale and incomplete snapshots cannot promise a fit. In weekly planning, review exceptions before applying one bulk change and Undo.
6. Open Night before and after closing the day. Compare the saved facts with Home and the next day's plan. Reviewing a draft must not change the day's totals.

## Design and product decisions

- Morning leads with the overview. It names a conflict first when one exists, then the next commitment. The lower sections keep their relative order as empty sections disappear.
- The adaptive sky follows the local phase. Text and icons use the foreground for the artwork beneath them. Increased contrast, reduced transparency, reduced motion and background activity all affect rendering.
- The two Home selections stay still while being read. A deliberate return can advance them. Today’s remaining timed deadlines come first. Past Someday deadlines stay on the deadline stack.
- Calendar setup can appear on Home, Plan or Morning. An explicit empty calendar selection stays quiet. Focus is the second discovery suggestion. No feature can take a second slot in a session or appear within 72 hours of another suggestion. Three dismissals retire that suggestion.
- Briefing speech uses installed system voices. Spoken names are opt-in. External voice model downloads, new Rust targets, automatic alarms and remote actions remain outside this pass.
- No Core Data model migration. Startup leaves Someday deadlines unscheduled. A legacy start exactly equal to an unplanned Someday deadline is interpreted as the old backfill. Independent starts keep their place. The change preserves the stored values.

## Contract review

- Verified that the existing 33 captured link patterns are intact. The shortcut uses the already supported Home link when a choice becomes stale or cannot be disclosed.
- Two widget snapshot filenames are additive. The accessibility inventory includes the briefing, Home stacks, Focus and a possible time cost in the composer. Retired UI no longer contributes identifiers. Stale copy and launch exceptions were removed.
- Keep remote deletion unavailable pending a real iCloud round trip. Hold Journal text capture, external replies, unverified prediction features and any changes to consent copy for their respective review.

## Initial verification before accessibility repairs

Xcode 26.6, Swift 6.3.3, iOS 26.5. Used one reusable iPhone simulator, one test destination and no parallel clones. Test data was synthetic. The review driver requires a debug simulator build, UI testing and disabled cloud sync. The six baseline pairs were captured on 5f1373b4. Cases for deadlines, calendar conflicts and habit activity use different records in the updated gallery.

The unit run executed 4,068 XCTest cases with 5 skips and 0 failures. Swift Testing ran 11 more with 0 failures. The skipped tests cover release-only widget defaults, two host tooling cases, instrumented screenshot export and a performance harness. Repeating the suite on the final simulator build confirmed 4,074 passes, five skips and zero failures. All three LB-next simulators have been removed.

UI exercises included the Home deadline gesture and action, the Morning calendar list and customization, the largest-text habit row and detail, calendar denial, and suppression after dismissal across the Plan and Home tabs.

The final simulator build and 16 repository checks passed. The native gallery includes 59 screens and states, 54 of them in both light and dark, seven largest-text views, and 12 earlier screens for comparison. Each of the 132 PNGs is 1206 × 2622. The companion accessibility page uses eight additional pre-audit captures. The gallery links and the archive contents were verified.

Five targeted UI journeys passed at least once. The Plan suggestion test also missed one dismissal during verification. The event landed inside the dismiss control while the prompt remained on screen. Two consecutive replays after a simulator reset passed without a code change. The follow-up below covers the intermittent tap.

### Initial accessibility findings

The four main tabs were audited using the native XCTest audit, with no issues filtered. These are findings, which can repeat across sizes and controls.

| Tab | Light, standard text | Dark, largest text |
| --- | --- | --- |
| Home | 6 contrast, 2 Dynamic Type, 2 hit area | 2 contrast |
| Plan | 17 contrast | 2 contrast |
| Track | 4 contrast, 2 Dynamic Type, 9 clipping | 2 contrast, 1 Dynamic Type, 1 clipping |
| Journal | 2 contrast | 2 contrast |
| Total | 44 | 10 |

The initial report could locate 14 labels. Running individual native checks before font resizing helped locate the remaining issues. In particular, a 44-point frame did not always produce a 44-point hit target, and offscreen labels could be measured against the wrong surface.

### Device and release checks

- [ ] Verify on hardware, including launch and scrolling measurements, actual speech, iPad layouts, Health access, a real-data upgrade and shared iCloud state on two devices. Watch requires its own runtime or CI. Keep destructive deletion unavailable.
- [x] Run the SwiftLint baseline.
- [ ] Verify target membership in a Watch-capable environment. The initial local check stopped at the Watch scheme.
- [ ] Revisit the conditional roadmap separately, including journal reflections that require private text, causal attribution of postponed work, evidence for weekday predictions, and actions outside the app.

## Native accessibility and journey follow-up

- [x] Recover the 10 day-planning and 11 tracking and workspace journey descriptions
- [x] Map the unnamed controls by running contrast and hit region checks before Dynamic Type reflows the hierarchy
- [x] Restore the rendered Home backdrop and its existing depth policy
- [x] Confirm all four tabs pass the complete unfiltered native audits
- [x] Repeat calendar setup, dismissal, Undo and cross-tab suppression
- [x] Run E01–E10, F01–F11 and the five focused regression journeys
- [x] Rebuild and rerun the unit and repository checks
- [x] Review updated screenshots, package evidence and clean up the one test simulator
- [x] Verify that the split by area produces the identical file tree

### Simulator results

The four roots passed native XCTest audits in all five configurations. The original 44 light and 10 largest-text findings fell to zero. The broader pass surfaced 20 additional contrast reports, mostly repeated dock labels. Larger dock text, a clear field behind the Home count and a shorter status bar fade resolved them. All five Home audits passed again after applying the standard counter radius. The audit has no issue exclusions. These automated checks do not validate real speech or hardware interaction.

The unit plan passed 4,076 cases and skipped five. That includes 4,065 passing XCTest cases and 11 Swift Testing cases. The five existing skips are listed above. All 16 handoff checks passed without changing the identifier or copy rules for the accessibility fixes.

All 21 journeys passed together in 529 seconds. They produced 101 named screenshots. The five focused regressions passed on the same build. After the unit run, the first grouped repetition started in onboarding and never reached the calendar. Three independent launches and an exact rerun of the three grouped iterations then passed with no code change. Each included dismissal, Undo, a second dismissal and switching to Home. The unexpected first launch was separate from the dismissal issue and its cause remains unconfirmed.

The updated gallery has 259 native screenshots, including 12 earlier captures for comparison. It covers 54 screens in both modes, seven additional interaction states, seven largest-text screens, four Home skies, 20 audit captures and the 101 journey steps. All gallery links and archive files were verified. The single test simulator was removed after capture.

### Reproduce

Set `LB_SIM` to a disposable simulator’s UDID and run `bash scripts/test-lifeboard-journeys.sh` on a Mac with the simulator runtime installed. This seeds and resets synthetic app data on that one simulator. It runs the 21 shared journeys, five focused regressions, then four tab audits under each AccessibilityUI configuration. XCTest keeps full-size screenshots with the step names.

The Plan test taps the actual dismiss button, confirms Undo, restores the suggestion, dismisses it again and switches to Home. The button has a 48-point hit area and the day canvas stays inside its own scroll bounds.

The Home root again uses the rendered atmosphere at the chosen quality setting. At the largest text size, Home and Track use short headings. Long task names and times wrap on Home. Scroll to reach Start when the first card extends below the screen. The onboarding handoff offers the first eligible task when Now is empty without changing its scheduled day or adding it to today's agenda.
