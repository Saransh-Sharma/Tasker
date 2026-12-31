# LifeBoard Folio native review

[Open the private catalog](https://lifeboard-folio-review.feistypark.chatgpt.site) · [Implementation and test coverage](https://lifeboard-folio-review.feistypark.chatgpt.site/#cover/H01) · [LifePortfolio](https://lifeboard-folio-review.feistypark.chatgpt.site/#book/H01)

The working tree on `codex/lifeboard-next` starts at `4cade1b8`. The [coverage table](folio-coverage.md) records implementation and gaps. The [acceptance checklist](folio-implementation.md) tracks the stronger scenario tests. Keep each scenario open until its writes, cancellation, restoration and accessibility checks have evidence.

## What the catalog shows

The interactive catalog and the original PDF follow the same 68 IDs. The hosted reader keeps the 71-page document intact. New Mac captures and current verification results live in Compare and Coverage. Each PDF page pairs the earlier iPhone and iPad screens with a representative native capture on each device. Pages 69–71 show the twelve Home presets. The interactive catalog also exposes other frames, implementation notes, acceptance criteria, sources and a separate Approved design comparison. Click a frame to enlarge it. Notes are saved locally when browser storage is available. Export them before moving the catalog.

| Evidence | Origin | Limits |
| --- | --- | --- |
| Before | Previously built simulator app, LifeBoard 2.4 build 10, saved before this pass | An existing build. Its exact source revision was not established. |
| Native build | Debug builds during this pass on an iPhone 17 and 11-inch iPad Pro simulator | Each simulator has 49 distinct Before frame files. Current frames combine several native runs and show test data. Journeys can share routes. Some show an empty, unavailable or related screen. |
| Approved design | 204 web prototype states and 188 archived product images | Three design states per journey. Related originals are labeled. This view does not show a native build. |
| Mac | Running arm64 Catalyst Debug app from the baseline and working tree, with disposable storage and an ad hoc local signature | The test harness captures the app window or the actual presented controller. Home is labeled as the entry point when an older sheet was unavailable. No signed release, real account or CloudKit claim. |

These are seeded simulator screens. Test records, date, time, permissions and feature flags can differ. The clock can differ from the greeting. A preset isolates its own widgets for comparison. Linked views keep other pins. A layout preview alone does not trigger a return after time away, clear a real agenda or advance the time of day. Capture and settings screens stand in for some live microphone, Watch, import, onboarding and recovery steps. The individual notes give the relevant boundaries.

## Verification

- Built the LifeBoard scheme from `LifeBoard.xcworkspace` for the iOS simulator and an arm64 Mac Catalyst destination. Both include the Botijo script, license, fallback art and compiled Metal library.
- The iPad unit selection passed 917 XCTest cases and 11 Swift Testing cases. The subsequent iPhone selection passed 918 XCTest cases and 11 Swift Testing cases, including an additional check that reading Eva’s model preference leaves the saved values alone. The two runs overlap. This includes an observer reloading preferences during onboarding, the save boundary for an expanded Plan editor and the selection and search state for Settings.
- [Results by journey](folio-test-results.md) links the per-device comparisons and lists the latest result for each named iPhone interaction test. Overlapping suites, retries and frames are counted separately from acceptance. The first iPhone run was recovered from its console log after the result bundle failed to finalize. Later runs use independent bundles. A passing UI test covers only the assertions it contains.
- On the 11-inch iPad, the rotation test starts with Track in portrait, rotates into two columns, navigates to Home and Plan, opens Journal Calendar, then rotates back. The selected Calendar remains visible. Landscape images are simulator display captures oriented for reading. The empty month is a fixture state. The browser’s iPad comparison includes the additional views.
- Rebuilt Catalyst after the later Plan, Journal, Settings, onboarding and Eva refinements. The running app was captured on Home, Journal, Track, Plan and the two Settings pages. These frames do not exercise all editor saves or account changes. We checked [menu bar capture](https://lifeboard-folio-review.feistypark.chatgpt.site/#compare/H01/mac/menu) against a separate app container. The first save returned an Inbox receipt, removal detached the item, restoring it read six open tasks again and navigation selected Track.
- [Notification and menu bar audit](folio-mac-and-notifications.md) records remaining hardware and delivery checks.
- [Layout tests](../../LifeBoardTests/FolioLayoutTests.swift) exercise twelve presets at one through six columns, explicit First visit pins, persistence, shared changes, isolated account changes, stale edits, Undo and preservation of custom trackers.
- [Sidekick tests](../../LifeBoardTests/FolioSidekickTests.swift) include the touch centroid after cancellation, five mood labels, reduced motion, identity fallback, locked-note retry and stale Eva replies.
- Compared the iPad task sheet and weekly workspace again after correcting button clearance and blank day rows. Checked the running focus timer and the unfinished-work sheet with four earlier tasks on both form factors.
- Verified the browser can decode the comparison for every ID in all four views and all 12 layouts across three platforms. Checked enlargement, note persistence and widths from 320 to 1,728 pixels. Verified 71 PDF pages and all 68 journey titles.

## Review windows and input

- Choose the device with 1, 2 or 3. Use 4 for the approved design. B cycles the comparison, and the arrow keys switch journeys. On touch screens swipe an individual multi-image preview to step through it.
- Use the PDF page field or scroll. The selected journey and its feedback follow the page. Layout appendix pages have no journey note. Feedback stays in this browser until exported.
- On native Home, check the same selection before and after resizing around 724 points of usable width. Wide windows can put the card stack and widgets side by side. Editing, VoiceOver and larger type preserve one column.
- On Track, test a 903-point content area and then 904 points. At the larger width, habits and signals share the screen with logging and routines. Reduce the window again with a signal editor open. Its changes must stay attached to the same signal.
- In Journal, watch the same date above and below 760 points. In Settings, search for Quiet hours, narrow the window and choose All settings. Verify the query and selection. In Plan, expand an editor with a pending save, then repeat with a failed write. A failed save should leave the draft available in the pane.
- Compare the native switcher with the compact dock and check the menu shortcuts, hover, focus rings, keyboard dismissal, rotation, scrolling to the final item and the visible Undo receipt. Recheck window restoration in a signed build.
- The interaction references are Apple’s [iPad design session](https://developer.apple.com/videos/play/wwdc2025/208/) and [Liquid Glass guidance](https://developer.apple.com/documentation/technologyoverviews/adopting-liquid-glass).

## Repeat safely

Use a dedicated disposable simulator. Never pass reset or seed arguments to a device with personal data. Choose the Unit test plan and the LifeBoard scheme. For a quick regression run, select FolioLayoutTests, FolioSidekickTests, LegibilityScenicTests and ScenicMotionTests. Use the full acceptance checklist for release testing.

For screenshots, the [debug route driver](../../LifeBoard/TestingSupport/ScreenReviewDriver.swift) accepts comma-separated routes with `-LIFEBOARD_REVIEW=` under `-UI_TESTING` and `-DISABLE_CLOUD_SYNC`. Use `-LIFEBOARD_PRODUCTION_EVIDENCE` and the established workspace fixtures. The optional `-LIFEBOARD_REVIEW_TODAY` flag is restricted to simulator debug review launches with sync off. The [fixture clock](../../LifeBoard/TestingSupport/HomeUITestWorkspaceSeeder.swift) otherwise keeps its original evidence date. The driver signals readiness in the app cache. Allow async data to settle and check the visible content before accepting a capture.

## Next verification gates

1. Sign iOS and Catalyst against the common key-value store entitlement. Verify real device sync, offline changes and account isolation. A live identity change clears Undo, rejects a stale edit and switches local records. Cloud exchange resumes on cold launch so an old response cannot be merged into a new account. Placement, sizes and local tracker identifiers remain on the installation.
2. Exercise swipes, drag and edge resize, scroll cancellation, multi-touch gaze, keyboard access, VoiceOver, reduced transparency, larger type and low power on hardware. Check animation, memory use and thermal behavior. Static captures cannot show those results.
3. Finish the open behavior gaps, especially goal-unit changes and historical totals, per-conflict backup recovery after relaunch, and durable approval and Undo for Eva. Rehearse concurrent edits, denied permissions and restoration in multiple windows. Run paired Watch and widget handoff checks before distribution.
