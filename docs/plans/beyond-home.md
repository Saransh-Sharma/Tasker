# LifeBoard beyond Home

**Design brief · 30 December 2026 · Proposed work**

Use immersive Home as the visual reference for **every other app screen**. Plan, Track and Journal are in scope alongside the secondary (L2) screens reached from every tab. Include presentations, search, capture, onboarding, settings, permissions, recovery and the paths back. Home itself is the reference. Preserve its rendered depth, functionality and performance.

This is a direction for the next design pass. The [delivery record](waves-4-5-delivery.md) describes implemented work. Follow the [design contract](../../DESIGN.md) for tokens, the [interaction guide](../design/LIFEBOARD_PRODUCT_UI_UX_GUIDE.md) for behavior and the [handbook](../product/README.md) for ownership of data.

## The first five seconds

Open a task from Home. The light should feel continuous, the title should immediately identify the task, and its next decision should be obvious. By the time the keyboard opens, the landscape should be quiet enough to forget. Going back should restore the same task and scroll position.

Two existing screens tell us how to do this.

- **Home** gives the day a place. Distant ridges, foreground detail, lighting and a reflected sky create depth. The selected task remains the visual anchor. Preserve its actual render quality.
- **Morning** gives the page a reading order. An illustrated edge leads into a compact overview. Its timeline belongs to the margin, content scrolls together, and detail appears only where it helps. Use that restraint when a screen contains a lot of information.

Carry the same light, ink, edges and sense of distance across the app. Adapt the amount of scenery to what the person needs to do.

## A first walkthrough

Use journey **E07** as the first end-to-end critique. It crosses the boundary between the immersive scene and a working screen.

| Moment | What the capture shows | Proposed improvement | Must still work |
|---|---|---|---|
| Home | A chosen task with an estimate | Keep this frame unchanged as the reference | Start on the selected task |
| Focus | A timer and a task | Let the time own the composition. Keep a narrow band of the same horizon and quiet the scene during concentration | Pause, resume and end remain reachable |
| Finish | A choice about the task | Use one short question. Separate finishing the session from completing the work | Keep open, complete and private notes preserve their meanings |
| Return | Home still has the task | Restore the same position and announce the result once | No duplicate session and no surprise completion |
| Task detail | A generic Task title, schedule chips and a small line for planned and recorded time | Lead with the task name. Put planned and focused time together, distinguish due from scheduled, and group notes and steps on a continuous page | The example still reads “30 min planned · 1 min focused”. The task is open and its private note stays private |

Next, compare a busy Plan day, an empty Focus history, a long habit name and a protected Journal entry. Those four cases expose different problems that a single attractive task screen cannot.

## Route checklist

Use this as a starting inventory. Before implementation, walk the actual destination switch, route factory, sheets, overlays and feature entry points. Add any missing route. A screen can reuse an existing treatment after review. Record that decision and its evidence. No row below marks a completed redesign.

| Area | Include | Proposed treatment and acceptance example |
|---|---|---|
| Plan | Inbox, Day, Week, Backlog, capacity, working hours, timeline and calendar setup | Put the date and the next constraint in the header. Keep the ruler and events on one legible plane. A dark sky never obscures Now, the unit or a conflict. |
| Scheduling and review | Move and reschedule, Make It Fit, repair, overdue rescue, weekly planner, weekly review | Line up old and proposed times. Distinguish fixed events. Apply and Undo remain visible and unavailable changes explain why. |
| Tasks and projects | Task detail, subtasks, recurrence, dependencies, reminders, tags, areas, project list, board, milestones | Give the record its own title. Group timing, notes and steps by meaning. A long title wraps. The last item can scroll above the dock and keyboard. |
| Focus | Setup, countdown, interruption, finish, history, deep links | Keep time and controls dominant. Empty history names the period and offers a relevant next action. An ended session cannot reopen as a different session. |
| Track | Today, areas, habits, library, habit detail, routines, goals, care, reminders and history | Lead with today’s action. Align the week and label missed, excused and future days. Habit names wrap above the marks. A vertical swipe scrolls without changing the goal. |
| Health and food | Health connection, water, movement, sleep, workouts, body metrics, medication, nutrition, fasting and logs | Let the value and unit read together. Keep the source and recording time nearby. An unrecorded day, a measured zero and denied access look different. |
| Journal and library | Today, editor, calendar, search, notes, attachments, reflection, moments, patterns, trash and restore | Use a quiet reading surface. Recede to a narrow illustrated edge while writing. Protected content stays concealed through search, transitions, previews and relaunch. |
| Insights and Eva | Track entry, evidence, Eva sheet and retained tab, conversation, drafts, menus, proposals and receipts | Show the observation and its source together. Keep changes reviewable. Test sheet controls against their own keyboard and docked controls against their own dock. |
| Briefings and rituals | Morning, Now, Week, Catch-up, Night, voice and customization, start and close, previous work | Preserve the overview, the first conflict or next commitment, and the relative order of remaining sections. Check two and three timed busy events, overlaps, scrolling, speech and Undo. |
| Shared tools | Universal Capture, search, results, filters, suggestions, dictation, pickers, share/import, confirmation and error sheets | Prioritize the active field. Preserve the draft across cancel, interruption and a return from settings. Keep the actual exit action in view. |
| Setup and settings | First launch, preferences, setup center, calendar selection, connections, privacy, data, exports, help, permissions and recovery | Use the same material and typography with quieter art. A decision should state its consequence. Never add clutter to an intentional opt-out. |
| Other layouts and entry points | Compact and regular widths, Catalyst, split panes, landscape, deep links, notification, shortcut, Watch and widget handoffs | Keep the same hierarchy and privacy at the destination. Preserve platform controls. Verify system-owned presentations separately and respect their available styling. |

## Shared design decisions

1. **Composition.** Reserve the strongest emphasis for one useful object. A page can use an illustrated top edge, a small material transition or a quiet field of color. A full landscape is optional. Use the same daypart when crossing a boundary. Let density, privacy and attention decide how much remains visible.
2. **Reading.** Use semantic type and ink on the immediate surface. Paint contrast behind text when the sky crosses midtones. Keep numbers with units, dates with labels, and controls distinguishable without hue. Use a paper surface for paragraphs and charts. Avoid a separate floating card for every row.
3. **Motion.** Keep environmental movement subtle and slow. Hold controls still during reading and touch. Pause offscreen and in the background. Respect Reduce Motion, Reduce Transparency, Increased Contrast and the existing rendering budget. Reuse the shared atmosphere instead of starting another renderer for every card.
4. **Interaction.** Preserve native back gestures, selection, scroll position, keyboard focus and unsaved text. Let the visible presentation own its safe areas. Test every exit, including Cancel, Done, Return, dismissal, deep links, undo and relaunch. Keep destructive actions precise.
5. **Language.** Name the record or decision first. Use “No sessions this month” when the record is empty and “Couldn’t load sessions” on failure. Reserve explanations for ambiguity. Never turn a missing measurement into a zero or a missing streak into a judgment.

## Implementation order

- [ ] **Inventory first.** Trace registered and modal destinations. Capture the current state using sample records in both appearances. Mark each path as reviewed, needs work, awaiting evidence or intentionally unchanged.
- [ ] **Prove the direction.** Compare two treatments for the E07 route and the three non-Home tab headers. Review one dense view, one empty state and one editing state at phone size. Choose based on readability, continuity, tap accuracy and performance.
- [ ] **Build shared behavior.** Start with existing scaffolds, material, contrast and motion policies. Preserve native navigation and focus. Introduce a new shared component only when the same need occurs on multiple screens.
- [ ] **Work through every row.** Keep each change reviewable. Include one complete route from entry through a saved result or cancel and back. Prioritize the other tabs, daily work, private content, then smaller tools. The scope remains every non-Home screen.
- [ ] **Verify and publish.** Record the same route, fixture, time, appearance, type size and scroll position before and after. Document any mismatch. Add actual comparisons and reasons to the release report. Keep mockups labeled as proposals.

### Starting points in the workspace

- [Shell](../../LifeBoard/Foundation/Navigation/FoundationShellLayout.swift), [destinations](../../LifeBoard/Foundation/Navigation/FoundationShellDestinations.swift), [routes](../../LifeBoard/Foundation/Navigation/FoundationRouteFactory.swift), [screen scaffold](../../LifeBoard/DesignSystem/ScreenScaffold.swift) and [secondary shell](../../LifeBoard/Shared/UI/DestinationScaffold.swift).
- [Scenic landscape](../../LifeBoard/Foundation/Design/Scenery/ScenicLandscape.swift), [reading light](../../LifeBoard/Foundation/Design/Scenery/ScenicReadingLight.swift), [motion](../../LifeBoard/Foundation/Design/Scenery/ScenicMotion.swift), [Home](../../LifeBoard/Features/Home/Adaptive/AdaptiveHome.swift) and [Morning](../../LifeBoard/Features/Briefings/UI/BriefingCard.swift).
- [Task](../../LifeBoard/Foundation/Navigation/TaskRouteView.swift), [project](../../LifeBoard/Foundation/Navigation/ProjectRouteView.swift), [Focus](../../LifeBoard/Foundation/Navigation/FoundationFocusRoutes.swift), [history](../../LifeBoard/Features/Focus/UI/FocusHistoryScreen.swift), [habit detail](../../LifeBoard/Features/Habits/UI/HabitDetailScreen.swift) and [journey E07](../../LifeBoardUITests/DayJourneyUITests.swift).

## Evidence required for each change

Record route and return path, fixture, appearance, accessibility settings, before and after capture, observed problem, decision, expected benefit, tests, device and unresolved issues. Use the same sample data and crop. Keep private records out of screenshots.

- Check light and dark in morning, day, dusk and night. Include light appearance at night and dark appearance at midday. Inspect text, icons, empty placeholders, focus, selected and disabled states.
- Test maximum Dynamic Type, bold and increased contrast, reduced motion and transparency, VoiceOver order, button names, 44-point targets and non-gesture alternatives. Check text entry with the keyboard open.
- Exercise loading, empty, populated, offline, stale, restricted, error and restored states where applicable. Include a long title and enough items to force scrolling. Confirm the last control is reachable.
- Reuse one disposable simulator at a time. Run [the journey suite](../../scripts/test-lifeboard-journeys.sh) and the affected keyboard tests. The four-tab native audits cover the first screen of each tab. Add focused coverage for changed secondary screens.
- Verify touch, actual speech, energy and scrolling on hardware before claiming device readiness. Compare Home before and after any shared change. Preserve data, permissions and rollback behavior.
