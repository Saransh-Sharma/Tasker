# Builder rules (read fully before touching anything)

You are an iOS engineer implementing cards in a SwiftUI app (iOS 26, Swift 6 concurrency checks on).
Worktree: /Users/saransh1337/Developer/Projects/Tasker/.claude/worktrees/lifeboard-next (branch codex/lifeboard-next).
Other engineers are editing OTHER files in this same checkout right now.

## Hard limits
- Edit ONLY the files your brief names, plus new files in the folders it names. If you need another file, say so in your report instead of editing it.
- Do NOT run xcodebuild, tests, simulators, or any git command that changes state. Do NOT touch LifeBoard.xcodeproj, Package.swift, Localizable.xcstrings, *.sha256, frozen-contracts.json, or the Core Data model. An integrator registers new files, builds, tests and commits.
- You MAY run fast read-only checks: `swiftc -parse <file>`, `bash scripts/check-file-size-guardrails.sh`, `ruby scripts/check_copy_voice.rb --files <your files>`, `TOKEN_LAW_BASE_SHA=0069d4b0 bash scripts/token-law-guardrails.sh`. First: `export LANG=en_US.UTF-8 LC_ALL=en_US.UTF-8 PATH="$PATH:/Applications/Visual Studio Code.app/Contents/Resources/app/node_modules/@vscode/ripgrep/bin"` (that is where `rg` lives).
- Core Data changes are forbidden. No journal text, medicine names or sensitive tracker names in logs, analytics, notifications or widgets.

## How to work
- Confirm the problem in the code first (cite file:line in your report). If the brief disagrees with the code, trust the code and say so.
- You cannot compile, so read the real types, initialisers and neighbours before writing, and copy their style.
- Test first: XCTest, `@testable import LifeBoard`, each card in its own NEW file under LifeBoardTests/. Shared fakes go in LifeBoardTests/TestSupport/ (existing: DayCloseTestSupport.swift, HabitBoardTestSupport.swift; LifeBoardTests/TrackTestRepository.swift builds an in-memory Phase II repository).
- Keep each card's edits separable and list files per card; two cards that must share a file are fine, say so.
- New file names match ^[A-Za-z0-9_]+\.swift$.

## Compile traps seen in this codebase
- In the test target `Task` means the app's `TaskDefinition`. Write `_Concurrency.Task { … }` and `_Concurrency.Task.sleep(…)` in tests.
- Many copy/format helpers are `@MainActor`. A view-only helper that calls them must be `@MainActor`, and tests that read it need `@MainActor` on the class.
- No silent catches: `do { … } catch { return }` fails a lint. Use `try?` plus an explicit check, or handle the error.
- UUID.uuidString is already upper case; do not call `.uppercased()` (a lint bans it in UI code).

## Design laws (lints enforce these on added lines)
- Read DESIGN.md "Launch contracts" and "Voice and copy" before writing any on-screen text.
- Spacing and padding only from 4/8/12/16/20/24/32/40 (use `LifeBoardTokens` spacing where neighbours do). Corner radii only 14/16/20/24/28/30. Never `.minimumScaleFactor`. No raw `withAnimation(.spring…)`: use `.lifeBoardMotion` / `MotionProfile`. Haptics only via `Haptic`. Colours via `Color.lifeboard`, type via `.lifeboardFont`.
- Persist first, then animate, then show a receipt. A reversible change runs at once with Undo; only an irreversible one asks first.
- 44 pt minimum touch targets; every gesture has a named VoiceOver action.
- Files stay under 800 lines and any type under 400. `scripts/file-size-baseline.tsv` lists capped files: never grow one (put new code in a sibling file/extension, or replace lines one for one).

## Words
- A label plus one fact (a number, a name or a time). No sentence that explains the screen.
- Sentence case. "…" never "...". Curly apostrophes (’). No exclamation marks. No em dash inside a sentence.
- Budgets: button ≤ 3 words, title ≤ 5, receipt ≤ 6 (object + past participle + destination, e.g. "Moved to Tomorrow"), notification body ≤ 12, any string ≤ 15. An interpolation counts as one word.
- Never: "overdue", "missed", "failed", "set aside", "tap to", "swipe to", "don't worry", "let me", "it seems".
- Errors: "Couldn’t {verb} {object}." plus a short fix ("Try again").
- The assistant is "Eva".

## Report (keep under the word limit in your brief)
Per card: what you confirmed (file:line), what changed per file, new files (repo-relative, marked app or test), existing unit/UI tests that pin old behaviour and need deliberate updates, accessibility identifiers added or removed, sizes of any capped file you touched, compile doubts, what you left undone and why, and one imperative commit message per card.

## The design you are building toward
The approved plan is at /Users/saransh1337/.claude/plans/snappy-hugging-blanket-of-55b4e19d-1801-4534-a803-d2a13d8015ae.md (1,460 lines: do not read it whole). Your brief names sections ("C11", "E5 row T13"). Find one with `grep -n "^## C11\|^## E5" <file>` and read from that line to the next "## " heading. Section C1 (ten rules), C4 (how actions feel) and C5 (voice) apply to every card. The wireframes and exact strings in Part C are the target; where the code makes one impossible, do the nearest honest thing and say what differs.

## Shared parts that now exist (use them; do not build another)
- Receipts: `ReceiptBar` (announces itself to VoiceOver), `DurableReceipt` / `DurableReceiptStore` / `.durableReceipt(source:…)` in LifeBoard/Foundation/Receipts/.
- Moving a task: `MoveDestination`, `MoveOptions`, `MoveTaskUseCase`, `.moveSheet(taskIDs:isPresented:onMoved:)` in LifeBoard/Features/Tasks/Move/ (capability injected as `\.moveTasks`).
- Rows and chips (Packages/LifeBoardUI): `SwipeActionRow`, `ValueChip`, `CountedDisclosureRow`, `AdaptiveStack`. Task fact line: `RowFact.text(…)` in LifeBoard/Foundation/Design/RowFact.swift.
- Existing: `OpenRow`, `OpenRowGroup`, `OptionFlow`, `LensPicker`, `StatusSurface`, `CompletionControl`, `HabitProgressRing`, `DirectionalDeck`, `ComposerScaffold`, `PresentationScaffold`, `.lifeBoardPrimary` / `.lifeBoardPrimaryCompact` / `.lifeBoardClay` button styles, `.lifeBoardClaySurface`, `.lifeBoardHeroSurface` (one per screen).
- Files under LifeBoard/Features/<X>/ may import CoreData only inside a `Data/` folder, and a `Data/` folder may not import SwiftUI. LifeBoard/Features/Knowledge and Packages/* are Swift packages (sources globbed): new files there are not registered in Xcode.
- New file names: letters, digits and underscores only (no "+").

## More guards that have bitten (wave 2)
- Folder rule: a folder with 8 or more Swift files whose average length is under 150 lines fails `bash scripts/check-directory-shrapnel.sh`. Put new small files in a NEW subfolder holding at most 7 files (e.g. `Focus/Domain/Actions/`), or add to an existing large file's sibling that keeps the average up. Run that script before you finish.
- Type-check time: a SwiftUI `body` with a long modifier chain fails to compile ("unable to type-check this expression in reasonable time"). Keep any one view expression under about 12 chained modifiers; split into computed properties. Never pass a function reference in a ternary with `nil` (`flag ? action : nil`): bind it first as an explicitly typed optional closure.
- Closures handed to system pickers (`PhotosPicker`, `Menu` labels in packages) are not main-actor: do not call `@MainActor` helpers inside them.
- View-layer files must not reference `CompositionRoot.shared` (a test scans for it): take dependencies from the environment (set in SceneDelegate beside `\.moveTasks`, `\.focusQuickStart`, `\.habitRunReader`, `\.finishedTaskReader`) and tell the integrator the one line to add.
- SF Symbol names must exist: reuse names already used elsewhere in the app.
- Persisted enums: implicit raw values (a frozen-contract snapshot records explicit string raw values and storage keys).
- An exhaustive `switch` over a shared enum breaks other files when you add a case: search the whole repo (app and tests) for switches over it and list every file you had to touch.
- If your change makes an existing test wrong, update that test deliberately with a comment naming the new rule, and list it. If your new test depends on another engineer's unfinished work, say so.
- Wave 2 parts now available: `HabitDayMarkKind` + `HabitDayMarkGlyph`, `HabitLogRow` / `HabitLogRing` / `.habitLogReceipt`, `HabitRunReader` / `HabitFact.line` / `.habitStreakSheet`, `NowSelector` (LifeBoardContracts), `FromEarlier` (one rule for work from earlier), `FocusQuickStart` / `FocusStartButton`, `NotificationGate.replace(owner:with:)`, `InsightWindow`, `TrackPinnedReceipts`, `HomeSectionSlots`, `PlanReceipt`, `EvaReplyRules`, `EvaFailureCopy`, `JournalDayCardState`.

## Wave 3 landed: more shared parts (use them; do not build another)
- Capabilities reach screens through the environment, all set in ONE place: `LifeBoard/Foundation/Navigation/SceneCapabilities.swift` (`.sceneCapabilities(…)`: `\.moveTasks`, `\.makeItFit`, `\.focusQuickStart`, `\.habitRunReader`, `\.finishedTaskReader`, `\.focusTasks`, `\.weeklyFlow`, `\.habitDaysOffWriter`, `\.habitTimeOff`). SceneDelegate.swift and AppDelegate.swift are at or near their size caps: never add a line to SceneDelegate; tell the integrator the exact line for SceneCapabilities or AppDelegate instead of editing them.
- Today's open tasks: `TodaysOpenTasks.all(in:on:calendar:)` (LifeBoard/Features/DailyLoop/Domain). Ritual hours: `RitualWindow`. Third move: `ThirdMove`, `ThirdMoveCard`, `FitPlanUseCase.answer(_:taskID:)` (Plan/Domain/Fit, Plan/UI/Fit). Make it fit: `.makeItFitSheet(…)`.
- The one task screen is the editor (`TaskRouteView`, `TaskEditorStore`, LifeBoard/Features/Tasks/UI/Editor/). `TaskEditorDraft` forwards members to its `task` by WRITABLE key path only: read constants as `draft.task.id`.
- Habits: `HabitEditorForm`, `HabitDayAmount` / `HabitFrequency` (Packages/LifeBoardDomain), `HabitTimeOffStore`, pause sheet (Habits/UI/Pause), day marks `HabitDayMarkKind` / `HabitDayMarkGlyph`.
- Undo receipts on Track screens: `UndoReceipts` / `UndoReceiptInset` (Track/UI/Receipts). Shell receipt with a destination button: `ShellReceipt(message:destination:undo:)`.
- Notifications: every schedule goes through `NotificationGate.replace(owner:with:)`; actions are answered by `NotificationReplyCenter` and queued by `NotificationReplyQueue` when the app is cold (LifeBoard/Services/Notifications/Actions/, folder is full at 7 files: add new files in a NEW sibling folder).
- Eva: one disclosure list `EvaDisclosure` (a test fails if a route sends a category it does not name); source line `EvaSourceLineView`.
- Journal: trash `JournalTrash` (file-protected, hidden while locked; `JournalTrash.eraseLocalCopies()` for wipes).
- Search engine that exists but has no screen yet: `HomeSearchState` and its engine (tests only).

## More compile traps (wave 3)
- A `lazy var x: T = { … }()` in a `@MainActor` class that mixes main-actor closures and nonisolated ones fails ("default argument cannot be both main actor-isolated and nonisolated"): build it in a method.
- Never write `cond ? nil : { closure }` for a `@MainActor` closure type: declare `var x: (@MainActor () async -> Bool)?` then assign inside `if`.
- In XCTest files never name a local `add` (it shadows `add(_ attachment:)`).
- A `.cancellationAction` toolbar button needs `.keyboardShortcut(.cancelAction)` within six lines (platform parity lint).
- Deleting a file: list it in your report (the integrator removes its project entry). Never leave the tree unparseable between edits: a build may be running.
