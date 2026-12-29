# Waves 4 and 5: stock-take and execution plan

Draft 1 · 30 Dec 2026 · for review. **Implementation is paused until this is agreed.**

## 1. Where we are

| Wave | State | Evidence |
|---|---|---|
| 0 Trust fixes | Pushed on its own branch | No PR (`gh` signed out) |
| 1 True + shared parts | Pushed | Unit tests and static checks green |
| 2 Screens | Pushed | Same; retest fixes went in with wave 3 |
| 3 Flows | Pushed at `0069d4b0` | 3,718 unit tests, 0 failures; 16 of 16 static checks; 21 journeys driven on simulators |
| 3 fix pass | On the draft branch | 4 builders, about 35 fixes; no test run yet |
| 4 Reach, first half | On the draft branch | 14 cards; app and tests compile; no test run yet |
| 4 Reach, second half | Not started | Access, speed, words |
| 5 New ideas | Briefing content written only | Everything else not started |

The branch is 102 commits and 977 files ahead of master. The paused work sits on top, on the pushed branch `codex/lifeboard-next-draft`.

### What wave 3 proved, and what it did not

- **Holds up in the app:** Make it fit, capture, the task editor, focus, the weekly door, new habit, Settings, onboarding, Eva's opening screen.
- **Failed in part, fixes written:** Start and Close the day, Plan's day, Inbox, habit page, streak sheet, Areas, routine player, Journal at night, Insights at night.
- **Never run in waves 1 to 3:** the UI test suite. Only unit tests have run.
- **Never checked:** iPad, VoiceOver, largest text on the new flows, a real iPhone, the Watch, two iCloud devices.

### Loose ends carried forward

| Item | Goes to |
|---|---|
| Two-line paste shows one line; cause not found | 4A |
| Dropping a task on a week day can make a silent third move | 4A |
| "Fits next" and drops on free time save without a receipt | 4A |
| Dark titles at night on Track history and Plan's pushed day | 4A |
| Finished routines and doses never light "First one done." | 4A |
| Long habit names cut in the board's Week lens | 4B |
| No bulk "All to Later" / "All to Someday" in the weekly review | 4B |
| Six capabilities only reachable from screens nothing opens | Decision 3 |

## 2. What changes in how I work

Waves 1 to 3 lost most of their time to three things. The plan fixes each.

| What went wrong | From now on |
|---|---|
| Built while builders were still editing, so builds failed on half-written files | **Freeze, then build.** Builders finish, then one build loop, then the next batch starts |
| A whole wave landed at once: 544 files, faults found late | **Small batches.** Each is built, tested, seen in the app and pushed before the next |
| Faults were visible at a glance (cut text, dark on dark) but only unit tests ran | **Every batch ends in the app:** day, night and largest text, plus UI tests for the journeys it touches |

**A batch is done when:** unit tests pass · static checks pass · its UI journeys pass · a tester has driven it in day, night and largest text · you have the before/after shots · it is pushed.

From wave 3's timings, one batch takes me roughly 1.5 to 2 hours, most of it builds and simulator checks.

## 3. Wave 4: Reach

### 4A · Land what is written

No new features. Everything already in the working tree gets proved, then committed.

| Step | Work |
|---|---|
| 1 | Finish the build; run all unit tests; fix |
| 2 | Close the 4A loose ends above |
| 3 | Run the UI suite for the first time; repair stale tests; list real failures |
| 4 | Retest the failed wave 3 journeys, plus the new wave 4 ones |
| 5 | Commit by area and push |

**In it:** search (D45) · iPad Plan panes (D42) · Add Task intent with Undo (D43) · shared links into notes (D44) · one-tap Inbox filing (D46) · projects, sections, tags, templates (D47, M38) · 64 dead files removed (D48) · day plan and Journal widgets (T33) · habit comparison (T34) · one morning line (M34) · alarm at end of focus (M35) · Eva's proposal on the day (M36) · export and delete everything (M37).

**Special care: Delete everything.** It is tested only against throwaway stores. It ships hidden behind a debug flag until it has run on two real devices sharing an iCloud account.

### 4B · Access

Split by screen, not by card, so no two builders share a file.

| Lane | Screens | Cards | Done when |
|---|---|---|---|
| Day | Home, Plan, Tasks, capture, rituals | A1–A4 | Every title is a heading; every hold, swipe and drag has a named action; targets are 44 pt |
| Track | Track, habits, health, routines | A1–A5 | Same, and every habit state has a mark without relying on colour; Week lens puts names above cells |
| Mind | Eva, Journal, Insights, Settings, search | A1, A3, A4, A6 | Same, and Eva is usable at the largest text |

**First test:** `performAccessibilityAudit` on each of the four tabs. None exists today, so it is written first and fails first.

### 4C · Speed

One builder, in order. Each needs a measured before and after.

| Card | Change | Measure |
|---|---|---|
| A7 | Home shows its last saved frame, then refreshes | Launch to readable Home |
| A8 | Journal loads today first; analysis off the main thread | Tab tap to first text |
| A9 | Plan shows tasks and blocks before calendar and focus history | Tab tap to first block |
| A10 | Entry animations respect Reduce Motion | Unit test |
| A11 | Launch and scroll tests in CI; tap budgets as `JourneyBudgetTests` | The plan's 14 journeys |

### 4D · Words

1. **Recount first.** The plan's figures (354 two-sentence strings, 80 reassurances) predate waves 1 to 3.
2. **You review** the consent, privacy and safety lines before any change (W3).
3. Cut the densest screens that are still dense (W4), then sweep by area (W5).
4. Starter catalogue and seed text (W6).

**Done when:** no copy-check exceptions left (71 today) and no unlock, consent or data-loss fact was lost.

### Held out of wave 4

| Card | Why | What unblocks it |
|---|---|---|
| T32 Watch habits | No watchOS runtime on this Mac, no CI results | `gh` sign-in, so CI can build it |
| T35 Health link for habits | Needs a new Core Data version | Your OK |
| T37 Medicines from Apple Health | Possible in iOS 26, read only, permission per medicine | A real iPhone |
| D44 chips in the share sheet | Parser must move to a shared package first | After 4D |

## 4. Wave 5: New ideas

38 ideas: the plan's 37, plus briefings. Checking the code against them:

- **Already built along the way (4):** two-stop hold (19), Answer the reminder (27), Tap then Undo (28), Morning plan widget (30).
- **Partly there (4):** overhang (20), fact slide (22), habit key (29), ask and act (32).
- **To build (30).** Building all 30 at once would repeat wave 3's problem, so I ranked them by how often a person would meet them, and what they lean on.

### 5A · Briefings (your request)

| Card | Work | State |
|---|---|---|
| N38, N39 | Five briefings; wording for speech | Written, untested |
| N41 | Player: play, pause, next, one-tap mute, calls and headphones | To build |
| N42 | The card, its entry points, Siri commands, "Listen" on two notifications | To build |
| N43 | Settings › Voice: Heart, Michael, previews, speed, mute all | To build |
| N40 | Chotu voices on iPhone | Works on Mac; needs Rust's iPhone targets and your ear |

**Order:** card first (useful with no sound), then the player with the iPhone's voice, then Chotu. Adds about 7.4 MB.

### 5B · The day explains itself

The ideas no rival can copy, because they need the plan, the work and the journal together.

| # | Idea | First slice | Size |
|---|---|---|---|
| 3 | **Pick up here** | "Next line" when focus ends; shown on the task and Now card next time | S |
| 5 | **Done for today** | After the last must-do: "Done for today. 3 of 3." | S |
| 1 | **What gave way** | "In: Call insurer. Out: Expenses." in Close the day | M |
| 2 | **Answered page** | Select a journal line › Make task; the page says when it was done | M |

### 5C · Numbers you can open

8 comes first: the others show their evidence through it.

| # | Idea | First slice | Size |
|---|---|---|---|
| 8 | **Hold a number** | Capacity, focus minutes, habit counts › the records behind them | M |
| 15 | **Too soon** | "3 of 6 days" until there is enough data | S |
| 9 | **Real pace** | "Usually 1 h 20 · 6 tasks" when setting a duration | M |
| 10 | **What Tuesdays hold** | "Usually used · 3 h 10" beside free time | M |

### 5D · Fit, smarter

All three share one solver, so one builder does them in order.

| # | Idea | First slice | Size |
|---|---|---|---|
| 11 | **Which moves?** | Two options in Make it fit | M |
| 12 | **Cost of yes** | Composer: "Saturday · 1 h over", only when it goes over | S |
| 34 | **Fit in one tap** | One afternoon notification, only if over | M |

### 5E · Feel

One builder, because all of it is shared motion and haptics. Ends with a screen recording for you.

17 counted tick · 18 way back · 20 overhang · 21 bridge stitch · 22 fact slide · 23 focus strip · 24 still water · 26 first pick

### 5F · Outside the app

| # | Idea | Size |
|---|---|---|
| 29 | **Habit key:** a control that logs one habit | S |
| 33 | **Close by reply:** "Add a line" from the evening notification | M |
| 32 | **Ask and act:** Siri card for the next task; Spotlight finds tasks and habits | M |
| 36 | **Start bell:** an alarm at a task's start, two a day at most | M |

### Later, and why

| # | Idea | Why not now |
|---|---|---|
| 13 | Week with receipts | Needs 8, and overlaps the new weekly review; decide after using it |
| 4, 6 | Borrow a habit · Small day ahead | Need weeks of real history to be right |
| 7, 16 | Last page · Quiet ledger | Rarely met |
| 14 | Send slip | Part of consent; best done with your wording review |
| 25 | Dock slip | Polish on top of 5E |
| 31 | Work lens | Changes what every screen shows; needs its own design |
| 35 | Already counted | Depends on the held Health link |
| 37 | Two-part day | Largest risk in the set; two long Live Activities |

## 5. Order

```
4A Land ─► 4B Access ─► 4C Speed ─► 4D Words ─► 5A Briefings ─► 5B Day ─► 5C Numbers ─► 5D Fit ─► 5E Feel ─► 5F Outside
   │                                              ▲
   └── you: voices, decisions ────────────────────┘
```

- 4B and 4C touch the same screens, so they run one after the other.
- 5A can move ahead of 4B if you want it sooner. It only needs 4A.
- 5E comes after 5B to 5D, so motion is designed once on finished screens.

## 6. Decisions I need

| # | Question | My recommendation |
|---|---|---|
| 1 | One PR for everything, or one per wave? You chose one; it is now 977 files | Merge waves 0–3 first, then a PR per wave. Easier to review and to undo |
| 2 | Is the wave 5 cut right? | 5A to 5F now, the rest later |
| 3 | Six capabilities sit in screens nothing opens | Reconnect: delete a repeating series, reminder at any clock time, linking tasks to weekly goals. Retire: advanced filter sheet, life-area pinning, friction ritual (and its `/friction` command) |
| 4 | Days when the app was never opened: a gap, or "off"? Today they are off, so a streak survives without using a cover | Count them as a gap. It matches your cover and reconnect rules |
| 5 | A paused quit habit still gains clean days | Stop counting while paused |
| 6 | Saved 9 PM closing times: keep, or reset to the new 6 PM default? | Keep |
| 7 | Older "Next Task" and "Up Next" widgets beside the new one | Keep for now, so nobody loses a placed widget |
| 8 | Heart and Michael: good enough? | Listen to the two samples |

## 7. Risks

| Risk | Guard |
|---|---|
| Two unmerged branches drift further from master | Sign in to `gh` before 4B; merge waves 0–3 |
| Everyone is asked for Eva consent again, and cloud Eva is off until they agree | You approve the wording before release |
| Delete everything | Hidden until tested on two devices |
| Real-device behaviour is unknown | One device session after 4A, one after 5F; I supply the checklist |
| Wave 5 adds screens to an app we have been simplifying | Each idea must sit inside an existing screen; none adds a tab or a card to Home by default |
