# LifeBoard screen and interaction review

This is the execution checklist for the [rendering work](execution.md). A screenshot shows a resting state. A navigation receipt identifies the selected path. Neither establishes that a save or a gesture succeeded. Keep behavior assertions and restoration checks separate. Use a dedicated, disposable simulator workspace with cloud sync disabled. Use the enrolled test account only where a real service is needed. Keep private notes, health values, conversation contents and personal media out of screenshots and diagnostic output.

## Shared behavior

| Area | Action | Pass condition |
| --- | --- | --- |
| Navigation | Switch tabs, reselect a tab, interrupt a back gesture, open a nested sheet, change detents, cancel, reopen | Exactly one active scene per visible composition. The underlying tab keeps its scroll position, selection and draft. Background activity pauses when covered. |
| Controls | Tap, long press, drag, flick, swipe to reveal, open menus, undo, retry after cancellation | The intended native control wins the gesture. The light response adds no hit region. Each accepted action runs once. |
| Typing | Open, dismiss and reopen software keyboard, dictate with permission or deny access, attach a hardware keyboard | Caret and current action remain visible. Composer clears the dock, selection survives a return and invalid drafts are recoverable. |
| Readability | Check each appearance with all six dayparts, Increased Contrast, Reduce Transparency, Reduce Motion, large text, VoiceOver and RTL | Labels use semantic ink. The scene cannot intercept focus. Protected or unavailable data stays protected. Only enabled scenery animates. |
| Lighting | Move between surfaces during cloud cover and rapidly change themes | No doubled sky, orphaned mask, shifted foreground, stale history, displaced waterline or incompatible light phase. A scene cut resets temporal data. |
| Pressure | Toggle Low Power Mode, issue a memory warning, cover the app, lock and resume | Lightweight layers stay alive in Low Power Mode where motion is allowed. Hidden and thermally restricted scenes stop. Cache purge and recovery preserve the user's tier. |
| State | Start empty, seed data, force slow loads and offline mode, cancel and retry | Empty, loading, disabled, permission, failure, stale and recovered states remain reachable. No unexpected writes or repeated requests. |

## Five roots and modal entry points

| Surface | Exercise in sequence | Verify on return |
| --- | --- | --- |
| Home | All six phases, menu, day selection, pinned layouts, long list, drag widget, capture, task, ritual | Header and controls remain stationary. Flock, clouds, lighting, sun or moon and lake keep moving past 20 and 90 seconds. |
| Plan | Day, week, backlog, project, focus, Ask EVA, dismiss | Preserve the selected date and scroll anchor. No keyboard or dock obscures a primary action. |
| Track | Today, areas, history, quick log, edit and undo | Exactly one log per action. Card, graph and timeline agree following undo. |
| Insights | Overview, trends, review, activity, evidence, empty and permission states | Return to the same segment and range. Chart values, markers and labels stay sharp. |
| EVA | First launch, local setup, progress, storage failure, cloud consent, denied access, retry | Native dialogs stay legible. No download, upload or permission request is triggered by rendering. |
| EVA conversation | Type, slash commands, voice, scroll, send a synthetic prompt, stream, stop, retry, view history, restore a draft | Preserve transcript position and input. Streaming lowers rendering cost. End or cancel one of two active streams and confirm the other still receives priority. |
| Capture | Task, notes, tracker and journal variants, keyboard, dismiss, recovery, submit | New content persists once. Dismissal never creates a duplicate. The task illustration yields when editing starts. |

## Navigation routes

The names in the first column come from AppRoute. The last column lists the next behavioral check, independent of the screenshot run. Rows marked **Missing** use an absent record in this review. Repeat with populated fixtures before signing off those flows.

| Route | Visual focus | Required interaction and return |
| --- | --- | --- |
| taskDetail | Floating editor and keyboard | Edit, save, reopen, cancel an edit and confirm the saved title |
| habitBoard | Ring and completion feedback | Mark done and undo, then check the count |
| habitLibrary | Library and filters | Select a template, cancel creation and preserve filter |
| habitDetail | **Missing** habit | Restore a stale link safely, then log an amount on a seeded habit |
| trackerDetail | **Missing** tracker | Verify recovery and chart scroll after a real log |
| careLibrary | Grouped cards | Toggle an item and undo |
| health | Permission and sync status | Deny access, retry and inspect return state without a duplicate import |
| project | Seeded project | Open a task and return to the same project |
| routines | Collection | Change filters and open a routine |
| routine | **Missing** routine | Return safely and retry with a populated checklist |
| goals | Overview | Select progress, cancel and check total |
| goal | **Missing** goal | Reopen a populated goal and check a milestone |
| lifeMoments | Overview and media | Inspect a synthetic item and dismiss the viewer |
| journalDay | **Missing** protected day | Authenticate, edit a seeded day, background and verify redaction |
| journalSearch | Protected library | Search, switch scope, clear and return |
| weeklyReflection | Protected insights | Change the displayed week, save draft and reopen |
| notesLibrary | Note list | Filter, select and clear search |
| note | **Missing** note | Recover, then edit a synthetic note and verify selection |
| knowledgeFolder | **Missing** folder | Verify breadcrumb and back behavior on a populated folder |
| planDay | Day canvas | Scroll, schedule, drag, cancel and restore selection |
| planWeek | Week strip | Select a date, open Day and go back |
| backlog | Task list | Filter, file, undo, confirm deletion in disposable data |
| focusSession | Timer and actions | Start, pause, background, resume, end and check receipt |
| focusHistory | Calendar and totals | Inspect an ended session and return to the month |
| dayClose | Evening ritual | Review carryover, cancel and confirm no mutation |
| dayOpen | Morning summary | Follow a task link and return to the original day |
| weeklyPlanner | Restored legacy link | Land in the current workspace and pop exactly once |
| weeklyPlanningWorkspace | Weekly placement | Move a task and reverse the change |
| weeklyReview | Full-screen ritual | Check footer, interrupted commit and return |
| trackHistory | Timeline | Change range, scroll, open detail and restore range |
| wellness | Movement, sleep, body mass and workouts | Check all four typed selections, edit a sample and cancel |
| nutrition | Daily summary | Edit a synthetic meal, save and undo |
| fasting | Timer controls | Cancel start and restore an active fixture without losing elapsed time |
| insightEvidence | Empty evidence destination | Select a populated insight and return to the chart |
| healthInsight | Activity | Change range and inspect source permissions |
| settings | Settings hub | Open each of the 13 detail destinations and return |
| settingsDetail | Typed destination | Verify selected key against the independent route receipt |
| tokenGallery | Design reference | Inspect card and control variants at accessibility sizes |
| referenceDashboard | Dashboard reference | Compare light, dark, reduced effects and static treatment |

## Settings and other system surfaces

| Settings destination | Check |
| --- | --- |
| setupCenter | Enter, cancel and resume a setup step |
| planAndOrganize | Change a plan option and verify persistence |
| calendarAndHealth | Long status labels, denied access, retry and scroll |
| eva | Open the assistant settings and return to chat |
| reminders | Disabled and authorized states, long labels and switches |
| lookAndFeel | Change Still, Atmosphere, Depth, comfort and daypart, relaunch and verify preservation |
| dataAndHelp | Cancel export and return from a help link |
| lifeManagement | Open area and project details, edit and dismiss |
| llm | Change a test model preference and restore it |
| chats | Adjust a conversation setting and check its effect |
| models | Select, cancel and retry a download without touching user models |
| recovery | Inspect failure and recovery without destructive confirmation |
| notices | Scroll the full list and return from a license |

| Outside the app shell | Acceptance check |
| --- | --- |
| Launch, onboarding and Life Map | Test skip, next, back, restoring a partial setup and reduced motion. Ambient rendering yields to the movie and user input. |
| Share | Text, URL, unsupported item, save, cancel and error. Keep the host's keyboard, focus and dismissal behavior. |
| Widgets, controls, Live Activities | Full color, tinted, vibrant, lock screen, privacy redaction, deep links and repeated intents. Static backgrounds respect system presentation and refresh budgets. |
| Watch and complications | Check always-on dimming, reduced transparency, crown scrolling, capture and synchronization. Never run the phone's scene loop on a complication. |
| iPad and Catalyst | Resize, rotate, split view, second window, cursor, keyboard shortcuts and toolbar restoration. Confirm independent clocks and histories. |

The [source index](interaction-surfaces.json) lists target, file, declaration and call locations. Regenerate it with `python3 scripts/scene_art/screen_audit.py`. Review the changed locations alongside this matrix. A shared component can appear in many states, and system-owned controls keep their native behavior.
