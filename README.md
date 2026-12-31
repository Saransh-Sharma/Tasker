# LifeBoard

**Classification:** Current product overview
**Audience:** Users, product, design, engineering, QA, and support
**Capability status:** Current workspace; individual features may still require device or release validation
**Source authority:** [Product handbook](docs/product/README.md), [public capability matrix](docs/product/PUBLIC_CAPABILITY_MATRIX.md), and [completion status](docs/life-os/LIFEBOARD_UNIFIED_COMPLETION_STATUS.md)
**Last verified:** 2026-12-30 for navigation, briefings and the Waves 0–5 review. Rendering measurements are dated 2026-12-27.

> One place to run the life you actually have.

LifeBoard is a private, recovery-aware Life OS for organizing the responsibilities, routines,
health signals, knowledge, and decisions that make up a real life. It helps a
person decide what matters now, place work into time, act with less friction,
recover when the plan breaks, and learn from evidence without turning life into
a scorecard.

LifeBoard runs one operating loop:

`orient → capture → organize → plan → focus or track → recover → reflect → adapt`

The app is built for iPhone and iPad, includes Mac Catalyst, widgets, Live
Activities, App Intents and Shortcuts, Spotlight and notification routes, a
share extension, and a Watch companion with complications and durable capture.

## From Home to the rest of the app

[LifeBoard 2.4 release candidate](docs/plans/lifeboard-2.4-review.md) · Review findings and next steps

Start with the next task or check what’s due. Home keeps these two choices independent. Tap for details, swipe through alternatives or plan a deadline today. A Someday deadline stays visible until you deal with it. Browsing never changes your plan.

**Morning** starts with the day at a glance. It calls out a conflict or the next commitment, then shows the deadlines and activity that matter today. On a busy day, scrub the timeline at the left to read event names. **Now**, **Week** and **Catch-up** offer shorter reviews. **Night** brings together what happened, what needs closing and tomorrow’s first commitment.

Try a complete loop. Start Focus from a task, end the session and keep the task open. Return to that same task and compare planned with recorded time. The session counts even if you still have work to do.

- [Run a day](docs/guides/RUNNING_YOUR_DAY.md) or [review the Wave 4 and 5 checks](docs/plans/waves-4-5-delivery.md).
- [Design beyond Home](docs/plans/beyond-home.md) covers every other screen, from the three other tabs to sheets, editors and recovery states. It describes the next design pass. The current app still mixes immersive scenes and simpler detail pages.

## Adaptive Depth

Home opens onto a mountain lake. Birds shift above the treeline, clouds pass the sun,
and its reflection breaks across the water. At night the same ridge sits under a
textured moon. The landscape stays in place as you switch tabs, while the amount of
movement changes with the work on screen.

| Home in morning light | Eva at dawn |
|---|---|
| ![Home with a morning sun above the lake, transparent Home tile and capture bar](docs/design/blender/home-relevance/home-morning.jpg) | ![Eva at dawn with a small desk illustration, privacy choices and a glass composer above the water](docs/design/blender/home-relevance/eva-light.jpg) |

These are seeded iPhone 16 Simulator captures. [See the earlier navigation, night appearance and supporting screens](docs/design/blender/home-relevance/README.md).

### Choose how the scene moves

Open **Settings → Look & feel → Visual detail**. A saved choice survives app updates
and temporary changes in device conditions. Light and dark appearance are independent
of the time of day.

| Setting | What you see |
|---|---|
| **Still** | The same composition with ambient motion paused. |
| **Atmosphere** | A rendered landscape with moving sky layers and gentle scroll depth. |
| **Depth** | On supported devices, live water, changing light, reflected sky and a brief response to interaction. |

Debug builds start with Depth when there is no saved choice. Release builds still
start with Atmosphere while physical-device checks are open. Calm and Reduce Motion
pause ambient movement. Low Power Mode and streaming Eva replies use a lighter
animation path. Reduce Transparency and Increase Contrast replace glass with stable
opaque surfaces. The controls retain their positions and reading order.

### How the 3D artwork works

- **Blender builds the scene.** Six views of one valley share a camera and horizon.
  HDR environment lighting, material roughness, surface normals, bounced light and
  contact shadows give the landscape and illustrated objects their depth. The app
  ships the rendered images and lighting data. Building LifeBoard in Xcode needs no
  Blender installation.
- **Metal animates the lake.** On the Depth path, a compute pass reads the lighting,
  masks and wave field. It adjusts the reflected sky, stabilizes ripples across
  frames, applies motion blur to moving scenery and rolls bright highlights into
  the display range with a Blender AgX lookup table.
- **The interface stays native.** Floating controls use Liquid Glass. Home tiles show the
  landscape through clear glass. Feature illustrations still respond to shared light.
  The renderer leaves labels, charts, messages, photos and the keyboard outside
  the scene effects. Native content determines the height of each card.

### What has been measured

The [follow-up review](docs/design/blender/depth-review.md) covers the shared
render scheduler, independent preview measurements and the [maximum-text and
Night comparisons](docs/design/blender/large-text/README.md).

The [post-submission update](docs/design/blender/eva-starters.md) protects
unsent Eva drafts, moves suggested messages onto paper and records the two
frames on either side of a long scenic gap in Debug.

**LifeBoard 2.3.1 (9).** The [Release archive](docs/design/blender/release-2.3.1.json)
uses the app code from the [Morning tablet retest](docs/design/blender/home-relevance/README.md#morning-tablet-retest-on-december-28).
The signed Debug preview used a Depth override. Three Home and three Eva launches
on an 11-inch iPad Pro recorded 11,068 actual presentations. The longest gap
was 62.526 ms. Release keeps Atmosphere as the default. The earlier failed
simulator and iPhone runs remain in the record.

**LifeBoard 2.3.0 (8).** The [longer simulator sweep](docs/design/blender/depth-review.md#longer-simulator-measurements)
covered 1,613 measured seconds. 49 of 61 configurations passed on the
first try. Eleven of the 12 misses passed on repeat. Home and Eva both
averaged 22.22 fps on repeat, although Eva had a 121.9 ms gap above the
100 ms limit. A further Eva check peaked at 132.5 ms.
The [iPhone 15 Plus sample](docs/design/blender/depth-review.md#first-phone-check)
confirms full 607 × 1316 rendering and 129 presentations in five seconds on
Home. Sustained device pacing, battery use and heat remain open.

In the [original iPhone 16 Simulator comparison](docs/design/blender/idle.md),
Home and Eva each averaged **22.23 completed frames per
second** over 83 idle seconds. Eva’s longest gap fell from 217.3 to 71.1 ms. All
61 tested screen configurations met the 20 fps threshold in their measured windows
at full scenic detail. The 54 shortest checks covered five seconds each. These
measurements count Metal completions on the simulator. Physical display cadence,
battery use and sustained thermal behavior still need device validation.

Read the [design rules](DESIGN.md#adaptive-depth), [Blender and Metal guide](docs/design/blender/README.md),
[screen-by-screen review](docs/design/blender/interaction-matrix.md) and
[repeatable timing checks](docs/design/blender/idle.md).

## See the Life OS in action

The examples below illustrate product workflows from the earlier design. The [Depth gallery](docs/design/blender/current/README.md) shows the original pacing build. See the [Home and reading review](docs/design/blender/home-relevance/README.md) for the latest refinements.

| Orient and act | Plan around reality |
|---|---|
| ![A populated LifeBoard Home showing a partner launch task, calendar commitments, habits, and a calm daily timeline](screenshots/readme/01-home-command-center.webp) | ![LifeBoard Plan showing a realistic day with work, personal commitments, and available capacity](screenshots/readme/03-plan-day-capacity.webp) |
| **Track the systems that sustain you** | **Learn from evidence** |
| ![LifeBoard Track showing populated habits and wellbeing records with honest mixed history](screenshots/readme/06-track-habit-board.webp) | ![LifeBoard Insights showing evidence-led patterns from a populated personal history](screenshots/readme/15-insights-evidence.webp) |
| **Ask EVA, then review** | **Recover when plans change** |
| ![EVA showing a populated conversation and reviewable planning assistance](screenshots/readme/16-eva-proposal-review.webp) | ![LifeBoard recovery flow showing realistic overdue work ready to replan](screenshots/readme/17-recovery-overdue-rescue.webp) |

## Four tabs, and two screens you call

| Tab | Question | What it owns |
|---|---|---|
| **Home** | What matters now? | Daily orientation, Focus Now, signals, tasks, habits, timeline, Daily Loop, and recovery |
| **Plan** | When and in what order? | Inbox, Day, Week, Backlog, capacity, scheduling, Focus, weekly planning, and review |
| **Track** | What am I sustaining or learning? | Today's habits, routines, goals, trackers, care, wellness, nutrition, fasting, and Life Moments |
| **Journal** | What do I want to remember? | Today's entry, library, calendar, gallery, and patterns |

| Screen | Question | Opened from |
|---|---|---|
| **Eva** | Help me understand or change this safely | The header of every tab, and the composer |
| **Insights** | What changed, and what supports that conclusion? | Track |

Notes and Knowledge, Focus, Settings, projects, tasks, habits, health, and
other record details are typed destinations reached from those tabs. They do
not create competing global systems.

## Run every part of life

LifeBoard's onboarding and Life Management model can organize:

- **Work & Career:** deliverables, meetings, follow-ups, deep work, projects, and professional maintenance.
- **Life Admin:** home, errands, appointments, documents, bills, and recurring responsibilities.
- **Health & Self:** habits, movement, sleep, nutrition, hydration, body metrics, workouts, medication events, fasting, and recovery.
- **Relationships:** meaningful dates, commitments, shared plans, and intentional follow-up.
- **Learning & Growth:** reading, courses, skills, practice, and knowledge capture.
- **Creativity & Fun:** ideas, creative projects, recreation, and protected unstructured time.
- **Money:** current tasks, projects, habits, goals, and reminders related to personal finance; the broader financial LifeOS is defined as future direction, not shipped account aggregation or advice.

The organizing hierarchy is deliberately simple:

`life area → project or goal → task, habit, or routine → day/week placement → evidence and review`

## A day in LifeBoard

1. **Commit.** Home carries forward relevant work and asks for one intentional starting point.
2. **Act.** Focus Now, the timeline, tasks, habits, routines, and quick tracking keep the next decision visible.
3. **Repair.** Replan, Minimum Viable Day, EVA, and Overdue Rescue help when time, energy, or commitments change.
4. **Close.** The end-of-day ritual reconciles unfinished work, captures one line of reflection, and names tomorrow's first thing.
5. **Rest.** A closed day stops asking for more.

Every consequential action uses the canonical data path. A proposal is not a
mutation; successful reversible changes produce a receipt and expose Undo.

## Capture once, route correctly

The persistent Life Thread composer accepts typing or live on-device dictation.
It resolves deterministic commands first, parses task language, uses bounded
semantic classification where available, and falls back to EVA when the intent
is conversational or uncertain.

Universal Capture supports tasks, habits, journal entries, notes, tracker
entries, mood and energy, hydration, medication events, routine runs, and time
blocks. Classification never silently saves a record: the appropriate native
editor remains the review and commit boundary.

## Plan work around reality

Plan includes Inbox, Day, Week, and Backlog lenses. A day can be viewed as a
timeline or agenda and combines working hours, fixed read-only calendar
commitments, LifeBoard time blocks, task estimates, and open capacity.

The current **This Week** workspace replaces the retired weekly wizard. It
places work directly on days from Overdue, Inbox, and Anytime lanes, shows
capacity as both shape and text, keeps later days soft until needed, and writes
each accepted placement immediately through the receipt-backed planning path.

Focus sessions support scoped or unscoped work, duration setup, pause and
resume, interruption reasons, outcomes, reflections, notifications, startup
repair, and a Live Activity.

## Track systems, not perfection

Track provides:

- habit schedules, quantity/count outcomes, Board history, streaks, resilience, recovery, corrections, pause, and archive;
- quiet multi-habit tracking;
- goals with typed progress samples and links to tasks, habits, routines, and trackers;
- routines with ordered or branching task, habit, check-in, timer, instruction, and choice steps;
- generic trackers, hydration, mood and energy, medication events, history, and correction;
- wellness records, Apple Health connection, nutrition, fasting, and Life Moments.

Missing evidence is not failure, and an explicit zero is not missing. Health and
care language remains descriptive and non-clinical.

## Health and Apple Health

LifeBoard can read activity, walking distance, active/resting energy, hydration,
nutrition, body measurements, resting heart rate, workouts, and sleep from
Apple Health when authorized. Hydration, nutrition, body measurements, and
user-authored workouts support write-back; activity, energy, sleep, and fasting
remain read-only or local-canonical as appropriate.

Manual recording remains available when Health access is denied or unavailable.
Protected, stale, partial, duplicate, and retry states remain distinct.

## Journal, knowledge, and reflection

Journal supports private day-based capture, mood and energy, text, audio,
on-device transcription, document scanning, files and photos, protected routes,
search, semantic evidence, and weekly reflection.

Notes and Knowledge support spaces, folders, tags, smart collections, templates,
TextKit editing, links, attachments, indexed search, secure notes, biometric
unlock, trash and restoration, batch actions, and EVA-assisted work.

## EVA: a Chief of Staff, not an autopilot

EVA uses an explicit provider seam: optional Cloud EVA runs Luna through
LifeBoard's privacy-scoped service, Offline EVA uses installed MLX models, and
deterministic behavior keeps core workflows available without either provider.
It can answer questions, summarize the day, retrieve authorized context, break
down work, and prepare reviewable proposals. Cloud and local model output remains
bounded by schemas and canonical action pipelines.

Meaningful changes follow:

`request → explanation or proposal → Apply / Edit / Not Now → receipt → Undo`

The user can stop, continue, or retry generation. Remote context, where enabled,
requires account opt-in and category-specific grants; it never expands widget,
Watch, notification, Spotlight, or lock-screen disclosure.

## Private and accessible by design

- Core workflows are local-first; optional CloudKit and external integrations do not become alternate sources of truth.
- Journal, health, biometrics, semantic derivatives, and protected reflections use the sensitive-data contract.
- Widgets, Watch, notifications, and Spotlight receive small versioned, redacted projections instead of direct persistence access.
- VoiceOver, Dynamic Type, Reduce Motion, Reduce Transparency, Increase Contrast, keyboard/pointer access, low-power policy, and thermal pressure are functional modes.

## Documentation

- [LifeBoard LifeOS Product Handbook](docs/product/README.md)
- [Current Feature Catalog](docs/product/FEATURE_CATALOG.md)
- [Public Capability Matrix](docs/product/PUBLIC_CAPABILITY_MATRIX.md)
- [User Operating Guides](docs/guides/README.md)
- [Marketing Site Guide](docs/design/MARKETING_SITE_GUIDE.md)
- [Future LifeOS Blueprint](docs/product/LIFEOS_FUTURE_BLUEPRINT.md)
- [Cloud EVA Product and Technical Guide](docs/eva/CLOUD_EVA_PRODUCT_AND_TECHNICAL_GUIDE.md)
- [EVA and the Ultimate Life OS Roadmap](docs/eva/LIFE_OS_PRODUCT_ROADMAP.md)
- [Product Requirements](PRODUCT_REQUIREMENTS_DOCUMENT.md)
- [Current Architecture](docs/architecture/LIFEBOARD_V2_ARCHITECTURE_GUIDE.md)
- [Beyond Home design brief and route checklist](docs/plans/beyond-home.md)
- [Product UI and interaction guide](docs/design/LIFEBOARD_PRODUCT_UI_UX_GUIDE.md)

- [Design Contract](DESIGN.md)
- [Adaptive Depth artwork, material authoring and scene pipeline](docs/design/blender/README.md)
- [Simulator measurements and device acceptance](docs/design/blender/idle.md)
- [Implementation and Release Status](docs/life-os/LIFEBOARD_UNIFIED_COMPLETION_STATUS.md)

## Build and verify

Requirements:

- macOS with Xcode 26.5 and iOS 26 simulator support;
- Swift 6 from the selected Xcode toolchain;
- Node.js 20.19+ or 22.12+ for the marketing site.

All Swift packages used by the current workspace are in this repository; no
sibling feature-package checkout is required.

```sh
xcodebuild -workspace LifeBoard.xcworkspace \
  -scheme LifeBoard \
  -configuration Debug \
  -destination 'generic/platform=iOS Simulator' \
  CODE_SIGNING_ALLOWED=NO build

LIFEBOARD_TEST_DESTINATION='platform=iOS Simulator,name=LifeBoard Test iPhone,OS=26.5' \
  bash scripts/run-baseline-aware-tests.sh

bash scripts/check-documentation-current.sh
```

For the React marketing site:

```sh
npm install
npm run dev
npm run build
npm run check:marketing
```

## Repository map

| Path | Responsibility |
|---|---|
| `LifeBoard/` | iOS application, features, composition, persistence, and local assistant |
| `Packages/` | Shared contracts, tokens, UI, domain, calendar, transcription, and extracted features |
| `LifeBoardWidgets/`, `LifeBoardWatch/`, `LifeBoardWatchWidgets/` | Privacy-safe system and wearable surfaces |
| `LifeBoardShareExtension/` | Share-sheet capture |
| `LifeBoardTests/`, `LifeBoardUITests/` | Unit, integration, accessibility, performance, and seeded journeys |
| `DesignAssets/Blender/` | Editable Blender scenes and rendered masters for the landscape, brand and illustrations |
| `scripts/scene_art/` | Offline generation, packaging, shader checks and simulator comparisons |
| `docs/` | Current product, user, design, architecture, status, evidence, research, and legal documentation |
| `src/` | React marketing site |

The goal is not a perfect day. It is a life that can keep moving when the day is
not perfect.
