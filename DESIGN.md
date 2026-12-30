---
version: "1.3"
name: "LifeBoard Warm Intelligence"
description: "Target design contract for a calm, personal, premium life operating system on iPhone and iPad."
classification: "Canonical visual and interaction contract"
audience: "Product, design, engineering, and QA"
capability_status: "Current workspace design authority"
source_authority: "Swift semantic tokens and current design-system implementation"
last_verified: "2026-12-30"
colors:
  primary: "#2B2118"
  primary-pressed: "#4A3A2A"
  secondary: "#F0CD87"
  secondary-pressed: "#E5B96D"
  canvas: "#FFF7D8"
  canvas-muted: "#FAF2DA"
  surface: "#FBF3E2"
  surface-raised: "#FDF7E9"
  surface-recessed: "#F2E6C4"
  text-primary: "#2B2118"
  text-secondary: "#534433"
  text-tertiary: "#675947"
  border: "#E9DFC6"
  border-strong: "#A89572"
  focus: "#5A3D1E"
  inverse-text: "#FFFDF7"
  assistant: "#6842FF"
  success: "#536348"
  warning: "#76561E"
  error: "#A14E41"
  info: "#52616F"
  selected: "#F8EED0"
  chart-primary: "#536348"
  chart-secondary: "#975237"
  image-scrim: "rgba(43, 33, 24, 0.24)"
  hero-scrim: "rgba(255, 253, 247, 0.52)"
  hero-scrim-dark: "rgba(21, 26, 42, 0.58)"
  specular-rim: "rgba(255, 255, 255, 0.14)"
  specular-rim-dark: "rgba(248, 238, 220, 0.22)"
  dark-canvas: "#151B2D"
  dark-canvas-muted: "#111624"
  dark-surface: "#282A44"
  dark-surface-raised: "#2F3150"
  dark-surface-recessed: "#20233A"
  dark-text-primary: "#F7F1E7"
  dark-text-secondary: "#E0D8C9"
  dark-text-tertiary: "#C0B9AE"
  dark-border: "#4D526D"
  dark-border-strong: "#777C9B"
typography:
  display:
    fontFamily: "SF Pro"
    fontSize: 34px
    fontWeight: 700
    lineHeight: 1.12
  screen-title:
    fontFamily: "SF Pro"
    fontSize: 28px
    fontWeight: 700
    lineHeight: 1.18
  section-title:
    fontFamily: "SF Pro"
    fontSize: 20px
    fontWeight: 600
    lineHeight: 1.25
  body:
    fontFamily: "SF Pro"
    fontSize: 17px
    fontWeight: 400
    lineHeight: 1.4
  body-strong:
    fontFamily: "SF Pro"
    fontSize: 17px
    fontWeight: 600
    lineHeight: 1.35
  support:
    fontFamily: "SF Pro"
    fontSize: 15px
    fontWeight: 400
    lineHeight: 1.4
  metadata:
    fontFamily: "SF Pro"
    fontSize: 13px
    fontWeight: 500
    lineHeight: 1.3
  button:
    fontFamily: "SF Pro"
    fontSize: 17px
    fontWeight: 600
    lineHeight: 1.2
  metric:
    fontFamily: "SF Pro Rounded"
    fontSize: 28px
    fontWeight: 700
    lineHeight: 1.12
  metric-meta:
    fontFamily: "SF Mono"
    fontSize: 12px
    fontWeight: 500
    lineHeight: 1.25
rounded:
  field: 14px
  row: 16px
  card: 20px
  hero: 24px
  modal: 28px
  dock: 30px
  pill: 999px
spacing:
  xxs: 4px
  xs: 8px
  sm: 12px
  md: 16px
  lg: 20px
  xl: 24px
  xxl: 32px
  xxxl: 40px
  touch-target: 44px
  action-height: 48px
  composer-height: 52px
  phone-margin: 20px
  ipad-margin: 28px
  ipad-wide-margin: 32px
  compact-chrome-clearance: 132px
  readable-width: 680px
  content-max-width: 1080px
components:
  canvas:
    backgroundColor: "{colors.canvas}"
    textColor: "{colors.text-primary}"
  muted-canvas:
    backgroundColor: "{colors.canvas-muted}"
    textColor: "{colors.text-primary}"
  primary-action:
    backgroundColor: "{colors.primary}"
    textColor: "{colors.inverse-text}"
    typography: "{typography.button}"
    rounded: "{rounded.pill}"
    height: "{spacing.action-height}"
    padding: "{spacing.xl}"
  primary-action-pressed:
    backgroundColor: "{colors.primary-pressed}"
    textColor: "{colors.inverse-text}"
  secondary-action:
    backgroundColor: "{colors.secondary}"
    textColor: "{colors.text-primary}"
    typography: "{typography.button}"
    rounded: "{rounded.pill}"
    height: "{spacing.action-height}"
  secondary-action-pressed:
    backgroundColor: "{colors.secondary-pressed}"
    textColor: "{colors.text-primary}"
  grouped-surface:
    backgroundColor: "{colors.surface}"
    textColor: "{colors.text-primary}"
    rounded: "{rounded.card}"
    padding: "{spacing.lg}"
  raised-surface:
    backgroundColor: "{colors.surface-raised}"
    textColor: "{colors.text-primary}"
    rounded: "{rounded.card}"
    padding: "{spacing.lg}"
  decision-surface:
    backgroundColor: "{colors.surface-raised}"
    textColor: "{colors.text-primary}"
    typography: "{typography.body-strong}"
    rounded: "{rounded.card}"
    padding: "{spacing.xl}"
  hero-surface:
    backgroundColor: "{colors.hero-scrim}"
    textColor: "{colors.text-primary}"
    typography: "{typography.body-strong}"
    rounded: "{rounded.hero}"
    padding: "{spacing.xl}"
  hero-surface-fallback:
    backgroundColor: "{colors.surface-raised}"
    textColor: "{colors.text-primary}"
    rounded: "{rounded.hero}"
    padding: "{spacing.xl}"
  specular-rim:
    backgroundColor: "{colors.specular-rim}"
    textColor: "{colors.text-primary}"
    size: "{spacing.xxs}"
  metric-hero:
    backgroundColor: "{colors.surface-raised}"
    textColor: "{colors.text-primary}"
    typography: "{typography.metric}"
    rounded: "{rounded.card}"
    padding: "{spacing.md}"
  section-header:
    backgroundColor: "{colors.canvas}"
    textColor: "{colors.text-primary}"
    typography: "{typography.section-title}"
    height: "{spacing.touch-target}"
  live-state-pill:
    backgroundColor: "{colors.surface-raised}"
    textColor: "{colors.text-primary}"
    typography: "{typography.metadata}"
    rounded: "{rounded.pill}"
    height: "{spacing.touch-target}"
  recessed-well:
    backgroundColor: "{colors.surface-recessed}"
    textColor: "{colors.text-primary}"
    rounded: "{rounded.field}"
    padding: "{spacing.sm}"
  open-row:
    backgroundColor: "{colors.surface}"
    textColor: "{colors.text-primary}"
    typography: "{typography.body}"
    rounded: "{rounded.row}"
    height: "{spacing.touch-target}"
  selected-control:
    backgroundColor: "{colors.selected}"
    textColor: "{colors.text-primary}"
    rounded: "{rounded.pill}"
  focus-ring:
    backgroundColor: "{colors.focus}"
    textColor: "{colors.inverse-text}"
    rounded: "{rounded.pill}"
  assistant-surface:
    backgroundColor: "{colors.assistant}"
    textColor: "{colors.inverse-text}"
    rounded: "{rounded.card}"
    padding: "{spacing.md}"
  status-success:
    backgroundColor: "{colors.success}"
    textColor: "{colors.inverse-text}"
    typography: "{typography.metadata}"
    rounded: "{rounded.pill}"
  status-warning:
    backgroundColor: "{colors.warning}"
    textColor: "{colors.inverse-text}"
    typography: "{typography.metadata}"
    rounded: "{rounded.pill}"
  status-error:
    backgroundColor: "{colors.error}"
    textColor: "{colors.inverse-text}"
    typography: "{typography.metadata}"
    rounded: "{rounded.pill}"
  status-info:
    backgroundColor: "{colors.info}"
    textColor: "{colors.inverse-text}"
    typography: "{typography.metadata}"
    rounded: "{rounded.pill}"
  signal:
    backgroundColor: "{colors.surface-recessed}"
    textColor: "{colors.text-primary}"
    typography: "{typography.metric}"
    rounded: "{rounded.card}"
  composer:
    backgroundColor: "{colors.surface-raised}"
    textColor: "{colors.text-primary}"
    typography: "{typography.body}"
    rounded: "{rounded.dock}"
    height: "{spacing.composer-height}"
    padding: "{spacing.md}"
  modal:
    backgroundColor: "{colors.surface-raised}"
    textColor: "{colors.text-primary}"
    rounded: "{rounded.modal}"
    padding: "{spacing.xl}"
  display-copy:
    backgroundColor: "{colors.canvas}"
    textColor: "{colors.text-primary}"
    typography: "{typography.display}"
  screen-heading:
    backgroundColor: "{colors.canvas}"
    textColor: "{colors.text-primary}"
    typography: "{typography.screen-title}"
  section-heading:
    backgroundColor: "{colors.canvas}"
    textColor: "{colors.text-primary}"
    typography: "{typography.section-title}"
  supporting-copy:
    backgroundColor: "{colors.canvas}"
    textColor: "{colors.text-secondary}"
    typography: "{typography.support}"
  tertiary-copy:
    backgroundColor: "{colors.canvas}"
    textColor: "{colors.text-tertiary}"
    typography: "{typography.metadata}"
  metric-meta-copy:
    backgroundColor: "{colors.canvas}"
    textColor: "{colors.text-secondary}"
    typography: "{typography.metric-meta}"
  hairline:
    backgroundColor: "{colors.border}"
    textColor: "{colors.text-primary}"
    size: "{spacing.xxs}"
  strong-hairline:
    backgroundColor: "{colors.border-strong}"
    textColor: "{colors.text-primary}"
    size: "{spacing.xs}"
  image-overlay:
    backgroundColor: "{colors.image-scrim}"
    textColor: "{colors.inverse-text}"
  chart-primary:
    backgroundColor: "{colors.chart-primary}"
    textColor: "{colors.inverse-text}"
  chart-secondary:
    backgroundColor: "{colors.chart-secondary}"
    textColor: "{colors.inverse-text}"
  dark-canvas:
    backgroundColor: "{colors.dark-canvas}"
    textColor: "{colors.dark-text-primary}"
  dark-muted-canvas:
    backgroundColor: "{colors.dark-canvas-muted}"
    textColor: "{colors.dark-text-primary}"
  dark-grouped-surface:
    backgroundColor: "{colors.dark-surface}"
    textColor: "{colors.dark-text-primary}"
    rounded: "{rounded.card}"
  dark-raised-surface:
    backgroundColor: "{colors.dark-surface-raised}"
    textColor: "{colors.dark-text-primary}"
    rounded: "{rounded.card}"
  dark-recessed-well:
    backgroundColor: "{colors.dark-surface-recessed}"
    textColor: "{colors.dark-text-primary}"
    rounded: "{rounded.field}"
  dark-supporting-copy:
    backgroundColor: "{colors.dark-canvas}"
    textColor: "{colors.dark-text-secondary}"
    typography: "{typography.support}"
  dark-tertiary-copy:
    backgroundColor: "{colors.dark-canvas}"
    textColor: "{colors.dark-text-tertiary}"
    typography: "{typography.metadata}"
  dark-hairline:
    backgroundColor: "{colors.dark-border}"
    textColor: "{colors.dark-text-primary}"
    size: "{spacing.xxs}"
  dark-strong-hairline:
    backgroundColor: "{colors.dark-border-strong}"
    textColor: "{colors.dark-canvas}"
    size: "{spacing.xs}"
  layout-phone:
    padding: "{spacing.phone-margin}"
    height: "{spacing.compact-chrome-clearance}"
  layout-ipad:
    padding: "{spacing.ipad-margin}"
    width: "{spacing.readable-width}"
  layout-ipad-wide:
    padding: "{spacing.ipad-wide-margin}"
    width: "{spacing.content-max-width}"
  section-spacing:
    size: "{spacing.xxl}"
  wide-section-spacing:
    size: "{spacing.xxxl}"
---

# LifeBoard Design System

## Overview

This document defines LifeBoard's **target experience** for a future iPhone and iPad overhaul. It is normative for future design and implementation work; the live app may temporarily differ until that work is completed. Component names below describe design-language contracts and do not claim that matching code types already exist.

LifeBoard is a warm, personal chief of staff for a real day. It helps someone understand what matters, make one good decision, record reality honestly, and move on. It must feel calm, capable, friendly, and deeply considered—never like a productivity dashboard, a technical control panel, or a collage of widgets.

### Experience pillars

- **Quiet confidence.** The interface presents the next useful truth without demanding attention.
- **Personal warmth.** Copy, atmosphere, and small moments acknowledge the person and the time of day without becoming cute or performative.
- **Effortless orientation.** A person must understand the screen's purpose, current state, and primary action within two seconds.
- **Tactile directness.** Objects follow the finger, controls respond immediately, and spatial transitions explain where content came from.
- **Earned delight.** Rich motion and signature effects appear at meaningful boundaries, not as ambient decoration.

Every screen must have one dominant decision, a clear reading order, and progressive disclosure. Supporting information stays quiet until it becomes relevant. Prefer plain, human language over system terminology. Explain consequences before destructive or consequential actions, then provide a clear receipt and Undo where reversal is possible.

Premium quality comes from exact spacing, excellent typography, stable geometry, immediate feedback, and graceful state changes. More glass, more cards, more color, or more animation does not make a screen more premium.

## Colors

The palette is warm paper and cocoa ink by day, warm indigo and parchment by night. Use semantic token roles rather than literal values in feature work so appearance, contrast, and accessibility can adapt without changing meaning.

The table above drifted from the code twice, in both directions, and the
paragraph that used to sit here claimed the drift had been fixed when it had
not. It is now generated against `SemanticColorTokens` and pinned by
`DesignContractTests`, so the two cannot separate again without a test failing.

Dates, hints and captions share the 4.5:1 floor for normal text. Use type size,
weight and spacing to distinguish supporting copy. Avoid applying another opacity
to a resolved text color. The three inks are checked against all seven foundation
surfaces in both appearances with standard and increased contrast. Check glass
again against the actual backdrop, including Night with light appearance.

Dark appearance and daypart are independent axes: a night scene in light
appearance keeps the light canvas, and dark appearance at noon keeps a morning
scene — resolve both together through
`DaypartTokens.appearancePalette(for:colorScheme:)`, never the light-only
`palette(for:)`.

The whole app, every foundation root included, follows system appearance
(revised 2026-09-18; an earlier "paper at night" rule was based on captures
that were really light). The daypart is a second layer on top of either
appearance, so every root is checked in light and dark, each at morning,
golden hour, twilight and night.

- **Copy on the scene, not on a card** (headers, section headings, the Plan
  ruler) uses `inkPrimary`: the sky moves through mid-tones where secondary and
  tertiary ink have no headroom. Where it sits on the night sky it takes the
  fixed `foundationOnScenicDark` ink via `nightSkyAwareForeground`, decided by
  position against `AtmosphereDescriptor.nightSkyInkBoundary`, never by
  `textInverse`, which flips with appearance while the sky does not.
- **Warm accents are fills.** `foundationApricotAccent`, `foundationSageAccent`
  and `foundationSunAccent` are fixed pale values (1.5–1.9:1 on paper). Labels,
  meaningful glyphs, chart strokes and on/complete states use their
  `foundation*Ink` twins. Enforced by `scripts/token-law-guardrails.sh`.
- **System controls** take `foundationSystemTint` (cocoa in light, amber in
  dark), set on the shell and the UIKit window: system controls draw white on
  their tint, so a near-white dark tint erased the selected day.
- **Evidence:** `scripts/appearance-audit/` captures any surface in any cell
  and measures contrast from the pixels; `AppearanceContrastMatrixTests`
  measures every ink against every surface in all four appearances.

- **Canvas** carries atmosphere and negative space. It is not a card background repeated around every section.
- **Surface** groups content only when a boundary helps comprehension. Raised surface is reserved for the hero, a movable object, a proposal, or a receipt.
- **Cocoa primary** is the strongest reading and action color in light appearance.
- **Sun secondary** is a warm highlight for one secondary emphasis. It is not a warning color.
- **Assistant violet** belongs only to Eva identity, Eva affordances, and structured assistant context.
- **Success, warning, error, and info** describe recorded state. Never infer completion, health, wellbeing, or urgency from missing evidence.
- **Selected** is paired with shape, label, or selection semantics. Color alone must never communicate selection.
- **Hero scrim** is the adaptive veil between the scenic atmosphere and a hero surface's content. It is sized by the contrast it must achieve, not by taste, and it strengthens rather than disappears as the scene brightens.
- **Specular rim** is the lit edge of raised and floating clay. It is a material property, not an accent, and it never carries meaning or state.

Daypart color may softly influence the canvas and scenic background. It must not recolor semantic status, reduce text contrast, move controls, or change information hierarchy. Scenic art must preserve a quiet reading field; text over imagery requires the shared scrim and must remain readable across the image's full luminance range.

Support light appearance, dark appearance, Increase Contrast, and Reduce Transparency. Normal text must reach at least 4.5:1 contrast; large text, focus boundaries, and meaningful non-text controls must reach at least 3:1. High-contrast variants strengthen boundaries without turning the entire interface into outlined boxes.

## Typography

Use Dynamic Type-backed San Francisco typography. SF Pro carries navigation, tasks, conversation, and long-form reading. SF Pro Rounded is reserved for expressive metrics and rare friendly moments. SF Mono is reserved for aligned times, durations, and compact numeric metadata.

### Hierarchy

- **Display**: a short personal greeting or singular ceremonial moment; never a paragraph.
- **Screen title**: the destination or focused task.
- **Section title**: a meaningful change in content, not a label above every group.
- **Body and body strong**: primary reading, actions, and task content.
- **Support and metadata**: context that may wrap or move below primary content.
- **Metric and metric metadata**: recorded values with units, timeframe, and provenance nearby.

Use no more than three visibly competing typographic levels in one local composition. Do not use light font weights. Do not use uppercase for personality or hierarchy. Avoid center alignment outside onboarding, empty states, celebrations, and singular focus moments.

All meaningful text must scale without clipping. At accessibility sizes, stack metadata and actions, widen the reading surface where possible, and collapse grids before truncating. Journal and Eva prose must retain comfortable line length and line spacing. Never shrink type to preserve a card grid or one-line toolbar.

## Layout

LifeBoard uses an open canvas with deliberate islands of interaction. The default screen budget is:

- one hero decision or active state;
- zero to three relevance-ranked supporting signals;
- one visually dominant primary action;
- open rows or prose for ordinary content;
- deeper detail disclosed through navigation, expansion, or a secondary pane.

Avoid nested cards, duplicated counts, repeated headings, and grids where every item has equal weight. A card is justified only when its contents form one independent decision, summary, movable object, proposal, or receipt.

### Four tabs

- **Home — What matters now?** One Now decision, up to three honest signals, today's committed work, and concise day-ahead context. Mornings and evenings add one row for the ritual; they never replace the next task.
- **Plan — When should it happen?** A time canvas with day, week, and backlog views; scheduling is the primary activity.
- **Track — What needs recording or sustaining?** Today's habits first, loggable in place, then timely logs, areas and history.
- **Journal — What do I want to remember or understand?** Opens on today with a prompt and the day's facts ready to start from; library, calendar, gallery and patterns are one tap away.

Two more screens keep a full stack of their own and sit outside the dock:

- **Eva — Help me understand or safely make a change.** Assistant prose on the open canvas, with proposals, receipts, and Undo. Opened from the header or composer. The default sheet preserves the screen underneath. A retained Eva tab presentation also exists for compatibility.
- **Insights — What changed, and what should I do next?** One interpretation as the hero, then evidence in clay. Opened from Track's menu and history, and Track stays selected.

⌘1–⌘6 reach all six on iPad and Mac. **Focus** is a pushed destination — *What am I doing now?* — a distraction-free active commitment with timer state and clear pause, resume and finish controls, entered from the commitment it runs.

The dock used to be Home, Plan, Track, Insights, Eva. Journal, the screen people write in every day,
was two taps inside Track, while Insights and Eva are read on demand. Insights and Eva keep every
contract above: the root budget, the hero rule, the state surfaces.

### Continuity beyond Home

Home establishes the light, distance, materials and pace. Morning shows how to keep that atmosphere on a denser reading surface. Carry those qualities across **every screen beyond Home**, including the other tabs, secondary (L2) screens, presentations and interrupted states. The [design brief](docs/plans/beyond-home.md) maps the work still to do.

- Keep the same daypart and horizon through a push. Let the landscape recede as the content gets denser. Keep one visual anchor, such as a task title or a session timer.
- Let the header illustration meet the page edge. Use one continuous, legible surface for related facts and controls. Separate rows with space and alignment before adding another container.
- During typing, reading and sensitive actions, quiet the motion and strengthen the backing under text. Keep Back, Close, Done and Undo visible in their actual presentation.
- Choose icon and text contrast from the surface immediately behind them. Check the opposite pairings of light appearance with a night sky and dark appearance with daylight. Preserve an opaque, still fallback.
- A person returning from an edit should recognize the same record, position and next action. Closing a sheet restores its owner. An update should change only the affected state.

### Streaks

There is one rule, `HabitRun`, and every surface shows its stored result. Never count a streak from the days a screen happens to have loaded.

- A full day and a small day count. Skipped, paused, vacation and unscheduled days are ignored.
- A day not done spends one of two cover days. Seven days shown up earn one back.
- With no cover left the run ends. Coming back within a week and showing up twice in a row reconnects it, at most once in 30 days.
- The number is days shown up. Covered days never add to it.
- Weekly and monthly goals have no missed days; only a finished period that fell short ends the run.
- Quit habits get no cover: "clean 12 days" is literal.

### iPhone

Use a floating four-target root dock. Immediately above it, use a 52-point “Ask Eva or capture” composer capsule. After purposeful downward scrolling, the composer may compress into a 48-point orb; it must restore at the top or on tap. It must never collapse while editing, dictating, reviewing a proposal, waiting for a result, showing a receipt, or holding a draft.

Reserve measured bottom clearance for floating chrome; content must never disappear behind the dock or composer. Focused editors, immersive Focus sessions, customization, and daily rituals suppress competing global chrome. Root changes preserve each root's navigation state and use directional movement that reflects destination order.

### iPad

Use the four-tab switcher above root content at regular width. Open Eva and Insights from their existing controls. Constrain prose and forms to a 680-point readable width and primary compositions to a 1080-point maximum. Use a secondary pane only when both panes remain independently useful, such as task detail, Plan scheduling, Journal context, or Eva evidence.

Compact split-screen preserves the iPhone reading order with wider intrinsic rows. Regular width uses breathing room and conditional two-pane layouts. Wide and landscape layouts may show supporting context alongside the primary surface, but must not fill space with additional cards. Pointer targets, hover treatment, keyboard focus, and root shortcuts are part of the design.

### Adaptive behavior

Use the 4/8/12/16/20/24/32/40-point rhythm. Maintain at least 44 by 44 points for every interactive target. At large text sizes, use one content column, allow horizontal controls to scroll or stack, and keep primary actions reachable above the safe area. Support right-to-left layout by mirroring spatial navigation and directional affordances while preserving semantic meaning.

## Elevation & Depth

Depth communicates interaction and ownership, not decoration. Use five visual planes:

1. **Open canvas:** no shadow; atmosphere, prose, and ordinary reading live here.
2. **Recessed well:** tonal inset with a fine semantic boundary; use for fields, progress tracks, and embedded controls.
3. **Raised clay:** one shallow warm shadow, a hairline, and a specular rim; use for rows, supporting cards, charts, draggable objects, proposals, and receipts. This is the default material for content.
4. **Hero glass:** Regular Liquid Glass over the scenic atmosphere, for the single dominant object on a screen.
5. **Floating chrome:** Regular Liquid Glass for navigation, capture, lens rails, compact menus, independent floating widgets and toolbar controls.

Use clay for reading and evidence. Give the primary decision the strongest visual weight. Separate controls and floating widgets may share the landscape through regular glass, with one material per silhouette.

### The hero rule

At most one object per screen may claim hero glass. It is the object the screen exists to present: the Now decision, today's recorded state, the one interpretation, the invitation to begin. Independent floating widgets may use regular glass when their scene remains visible. Keep rows and reading surfaces on stable backgrounds.

Four constraints make the privilege safe, and all four are normative:

- **One per screen.** The claim is exclusive and belongs to the composition, not to the component. A hero nested inside another hero renders as floating clay, and that much must be enforced mechanically rather than by convention. Choosing between two candidate heroes *side by side* is the screen's decision, made explicitly where the screen is assembled — a section must never award itself prominence without knowing what sits next to it.
- **Contrast floor.** Hero glass composites a scrim beneath its content until body text reaches 4.5:1 and the metric numeral reaches 3:1 against the *scrimmed composite*, measured across the scene's full luminance range — not against the palette the scene is nominally using.
- **One silhouette, two materials.** The glass presentation and its opaque fallback share geometry, corner radius, padding, and reading order. Swapping materials must never reflow, resize, or reorder anything.
- **Never over evidence.** A hero may hold a title, one line of context, a metric numeral, a ring or truthful status, and one primary action with at most one quiet alternative. It may not contain a chart, a table, an evidence list, body prose, or an assistant message. A hero that has grown a second metric has become a dashboard and must return to clay.

Reduce Transparency, Increase Contrast, Low Power Mode, thermal pressure, an inactive scene, or unavailable shaders all resolve hero glass to floating clay with a strengthened hairline. Glass is an enhancement; the decision it carries is not.

### Glass discipline

Use Regular Glass by default. Do not use Clear Glass in the target system. Related glass controls must read as one surface and morph between stable silhouettes. Under Reduce Transparency, replace glass with an opaque semantic surface and a stronger border without changing layout.

Never place glass on ordinary rows, prose, charts, Journal entries, or assistant messages. Never stack glass on glass — hero glass sits on the scene, never on other glass, which is precisely what makes one-per-screen load-bearing. Avoid glossy highlights, hard black shadows, deep floating stacks, blur as hierarchy, and card-on-card nesting. Scrolling may simplify nonessential shadows while preserving tonal and boundary hierarchy.

### Specular rim

Raised and floating clay carry a thin light edge along the lit side, angled to the current daypart. It is what makes clay read as a soft solid catching light rather than a flat tinted rectangle, and it is the quiet half of "claymorphic liquid glass" — the half that appears on every card rather than once per screen.

The clay rim is static. On floating glass a one-point gradient outline follows cloud cover. Its path changes only when the bounds or corner radius changes. The outline ignores input and accessibility focus. Increase Contrast replaces this treatment with a semantic boundary.

## Shapes

Use continuous corners with a small, purposeful vocabulary:

- **14 points:** fields and recessed wells.
- **16 points:** interactive rows and compact content controls.
- **20 points:** raised decisions, proposals, and receipts.
- **24 points:** the hero surface and its opaque fallback.
- **28 points:** sheets and modal presentations.
- **30 points:** dock and composer clusters.
- **Pill:** primary actions, filters, selected lenses, and status capsules.
- **Circle:** single-purpose icon controls, capture orb, progress dial, and compact marks.

Shape communicates behavior. Pills imply compact actions or selection, circles imply one direct action, and cards imply an independent object. Do not mix arbitrary corner radii within one component family. During shared-element or glass transitions, source and destination must maintain a coherent silhouette without clipping text or controls.

The 24-point hero radius is shared by three things that must read as one object across a transition: the card that represents the surface elsewhere, the hero it becomes when opened, and the opaque fallback that replaces it under reduced transparency. Radius is not a decorative choice at this size — it is the continuity.

## Components

The components below are target design-language contracts. Implementations may use different type names, but must preserve their hierarchy, behavior, states, and accessibility.

### Decision surface

The decision surface is the single dominant object on a screen. It contains one short title, one line of useful context, one primary action, and at most one quiet alternative. It may show progress or a truthful status, but never a dashboard of metrics. On iPad it grows through spacing and composition, not oversized type or empty card area.

### Hero surface

The hero presents the main decision in glass over the scene. Limit it to a title, one line of context, one metric or truthful status, one primary action and at most one quiet alternative. Floating widgets remain visually subordinate.

It owns the exclusive per-screen claim, the contrast floor, and the opaque fallback described in Elevation & Depth. Screens without a single dominant decision may omit the hero and keep reading surfaces on clay. History, evidence, settings, and browsing surfaces have no hero.

When a hero is reached from a card elsewhere in the product, the card and the hero share a silhouette and the transition preserves it, so the object appears to open rather than to be replaced.

### Metric hero

One recorded value presented at reading scale: label, value, unit, and provenance, with an optional trend and timeframe. It is the single component for every "what is this number right now" moment, whether it sits in a card, a hero, a supporting row, or a grid.

Recorded, explicit zero, no record, stale, denied, and unavailable are six different states with six different presentations. A metric hero must never render an absent value as zero, and must never imply freshness it cannot support. Provenance travels with the value, because a number without a source is not evidence.

### Section header

A title, an optional count, and at most one trailing action. It marks a meaningful change in content, never a label above every group. One type size and one spacing across the entire product; a section header that has been individually restyled is a defect.

### Live-state pill

A compact glass capsule reporting genuinely live state — a running fast, a session in progress, a sync in flight. It carries the corresponding recorded-state signature effect only while that state is actually running, and becomes static the moment it stops.

A live-state pill must never be used for state that is merely recent, merely selected, or merely important. If it is animating, something is happening right now.

### Open row

Use open rows for tasks, events, habits, logs, evidence, and settings. Lead with title or value, follow with one restrained metadata line, and place status or accessory content at the trailing edge. Provide a full-row navigation target while keeping completion, disclosure, and destructive actions semantically distinct. At large text sizes, metadata moves below the title and trailing actions remain reachable.

### Signal strip

Show zero to three signals selected by current relevance, actionability, and freshness. Each signal communicates a single fact with label, value or state, timeframe, and direct destination. Loading, no record, explicit zero, stale, denied, unavailable, and error are separate states. Signals scroll on compact widths and may form a quiet row on iPad; they do not become a large metric grid.

### Morphing composer

The composer provides capture and Eva access without dominating the screen. Its states are compact capsule, capture orb, expanded input, dictation, tools, working, review, and receipt. State changes morph in place and preserve draft, keyboard focus, accessibility focus, and input mode — except a send, which ends editing: the keyboard goes away and the receipt is announced. A working or review state cannot be dismissed by automatic chrome compression, and only an outcome of the work ends it; a working state that nothing can end is a dead end. While the composer has the keyboard, its border shows it.

### Keyboard contract

Every text field follows these rules; the shared primitives in `LifeBoardUI` (`KeyboardExits.swift`) make them the default.

1. **Return does what its key says.** Each field declares a role: `send` for the capture composer, `next` for a title with a field after it, `done` for single-purpose fields, `newline` for prose (Eva, journal, notes). The key label matches the role. A typed Return is recognised anywhere in the text, autocorrected or not; a paste never sends itself.
2. **Every keyboard has a way down that keeps the screen and the draft:** Return or the keyboard bar's Done, a drag on scrolling content, a tap on content, and VoiceOver's escape gesture. (A hardware Esc cannot be offered: a focused text field consumes Escape.) A keyboard without a Return key (number, decimal and phone pads) always carries Done.
3. **Content stays live while typing.** A tap dismisses the keyboard and still reaches what was tapped, and content keeps scrolling. One-tap commit controls — task completion, habit rings — only dismiss while the composer has the keyboard; holds and scrubs still commit, and VoiceOver and Switch Control activation is never swallowed. Dashboard roots dismiss on any drag; Eva's transcript scrolls and dismisses when the drag reaches the keyboard.
4. **Navigation ends typing.** A root switch, a push or a pop puts the keyboard away and closes the tools tray. The draft survives.
5. **Programmatic focus waits for its field.** A request made before the field exists — from the orb, a Home card, or a sheet still dismissing — is held until the field can take it.
6. **One helper row above the keyboard.** Token suggestions while a token is being typed, otherwise the interpretation or the clarification. The keyboard bar carries `#`, `+` and `@`, so the token syntax is visible without a tutorial.

### Root dock and selected lens

The dock contains four equally reachable targets with one moving selected lens. Selection uses position, shape, label, and accessibility state—not tint alone. Root transitions originate from the selected target and settle before secondary content animates. On iPad, the same contract appears as a top switcher with pointer and keyboard behavior. The dock stays visible while the shell composer has the keyboard, and a tap on it switches roots and puts the keyboard away; Eva hides its dock while its own composer is focused, and its header chevron and Done remain.

### Commit control and receipt

Consequential actions use idle, running, success, recoverable failure, and cancelled phases. Running prevents duplicate submission while preserving input. Success feedback begins only after the canonical action succeeds. Failure keeps user work mounted and offers a specific retry. A receipt names what changed and exposes Undo when reversal is supported.

### Directional decision deck

Inbox, Rescue, and replanning decisions may use one front card on a stable deck plane. Drag follows the finger, reveals direction meaning before threshold, and settles or returns predictably. Every gesture direction has a visible labeled button, VoiceOver action, keyboard equivalent, and non-destructive default. Destructive outcomes require explicit confirmation.

### Focus dial

The dial presents settled progress around a dominant time or activity label. Active, paused, and completed states use text, shape, and color together. Scrubbing or direct manipulation uses magnetic alignment and threshold feedback. While a session is running the dial carries ambient motion within the budget above, so an active session reads as alive rather than frozen; it settles to a static progress presentation when paused, when completed, and whenever the ambient budget withdraws.

### Charts and evidence

Lead with one plain-language interpretation and one useful action. Charts are secondary evidence with labeled axes, timeframe, source, and a prose or table equivalent. Unknown data is not zero. Do not imply causation, health quality, or moral value through color, trend direction, or celebratory copy.

Charts and evidence are always clay and never glass, and never appear inside a hero. Translucency behind a data mark makes the mark's value depend on what happens to be behind it, which is exactly the property evidence must not have. The interpretation may be the hero; the chart that supports it sits below in raised clay.

A chart draws its reveal once, when valid data first appears or its range changes. Empty, denied, and unavailable states never sweep, because a reveal animation implies data arrived.

### State surfaces

Loading, genuinely empty, no record, denied, locked, offline, stale or partial, recoverable failure, destructive confirmation, and recovery must remain distinct. State surfaces replace final content geometry rather than floating above it. A successful-empty state offers one relevant next step; failure explains what remains safe and what can be retried. Protected content is never visible behind blur.

### Target compositions

- **Onboarding:** one question per step over the muted dawn hero video, a personal promise, an immediate CTA, and a single persistent Life Map the whole flow mutates. The map is a **weave**, not a diagram of the product: five faint operating strands sweep through a quiet Now anchor, and the person's own life areas are woven onto them as the only labelled objects. Strands stay unlabelled; the dock names the roots when Home arrives, so the roots never read as peers of the user's life. Progress is a small discrete track, never a percentage: a life is not a completion bar. The map carries no ambient motion of its own, because the hero video is the screen's one ambient timeline; it moves only when the person changes something, then settles. The persisted map—not sample content—is the payoff and transforms into Home.
- **Home:** greeting and date, one Now decision, up to three signals, open Today rows, concise Day Ahead, and lower-priority modules disclosed only when relevant.
- **Plan:** compact date and capacity context around the dominant time canvas; tasks move into open windows through direct manipulation and accessible move controls.
- **Focus:** one commitment, tactile dial, clear pause/resume/finish actions, minimal chrome, and a persisted completion receipt.
- **Track:** a greeting carrying an explicit daypart reading, then a compact quick-log strip on the control layer, then one hero for the active lens, then Areas and History in clay. Immediate reversible logs use lighter feedback than consequential commits. The daypart reading uses the celestial art already in the product — sun through the daylight phases, moon at night, positioned by how far the day has actually travelled — so two glances an hour apart differ.
- **Journal:** open writing and reading, calm line length, media that settles into the entry after commit, and derived context kept secondary.
- **Insights:** the interpretation is the hero — one claim, one recommended action, one completeness statement. Charts, tallies, and evidence follow in clay; provenance expands on request.
- **Eva:** assistant prose stays open on the canvas and never receives glass or a card. User messages use quiet clay. Glass belongs to the composer, the privacy bar, and — when there is no transcript yet — the invitation to begin, which is the empty screen's hero. Proposals, command results, receipts, and Undo receive bounded clay surfaces.
- **Recorded health surfaces** — sleep, movement, workouts, body metrics, meals, fasting, and nutrition — share one contract across three appearances. As a card elsewhere in the product: raised clay, one value, one unit, one provenance line. As a destination: one hero holding today's state and the capture action, then supporting clay, then the chart, then history rows. As a capture sheet: the clay composer kit with a glass commit bar. The three share a silhouette so opening one reads as the same object growing, and every value on all three carries its source.
- **Inbox and Rescue:** a directional deck with visible alternatives, honest empty/failure states, and one receipt for each committed batch.
- **Daily Loop:** a focused opening decision, current-day action, blame-free repair, and an evening close with one restrained completion moment.

### Motion and delight

Use the motion grammar **source → travel → settle**. Source establishes origin, travel preserves spatial continuity, and settle confirms the new state. Direct manipulation follows the finger without perceptible delay. Persistence precedes success motion and haptics.

Concentrate rich motion at five boundaries: capture, navigation, commitment, replanning, and reflection. Most microinteractions complete within 120–280 milliseconds; spatial transitions complete within 280–500 milliseconds; signature moments remain below roughly 800 milliseconds and never block the next action.

Content entering the viewport can rise, focus and settle. Repeated row actions stay restrained. The underlying landscape continues to move while it is visible and motion is permitted. Text baselines and touch targets remain stationary relative to the scrolling content.

#### Two tiers of motion

Motion in LifeBoard belongs to one of two tiers, and the tier decides the rules:

- **Boundary motion** is one-shot. It is triggered by an event, it plays once, and it returns to a settled state. Every signature effect below is boundary motion unless named otherwise.
- **Ambient motion** is continuous. It has no settled state — it has a bounded envelope, and it exists so the product feels alive rather than paused.

Ambient motion is a privilege with a budget, and the budget is normative:

- At most **one** ambient timeline per screen. Ambient surfaces share it; they do not each start their own.
- Limit the scene to **30 updates per second**. Use the [idle budget](#motion-budget) after interaction. Native scrolling, text editing and keyboard animations follow the system.
- Amplitude **at or below 2%** of the affected element's dimension, and never enough to shift a reading position or a touch target.
- Never behind body text, charts, evidence, or sensitive content. Ambient motion belongs to atmosphere, hero surfaces, and live indicators.
- Pause hidden or inactive scenes, serious or critical thermal states, Calm, Still, Reduce Motion and disabled app motion. Low Power Mode keeps the lightweight sky moving at a reduced cadence.

Ambient motion that cannot state its envelope is not ambient motion; it is a distraction, and it does not ship.

Comfort profiles change expression, not capability:

- **Calm:** crossfades and short state changes; no elastic or spatial flourish.
- **Balanced:** restrained spring, depth, and one-shot effects.
- **Playful:** slightly stronger elasticity, shimmer, and haptic texture without longer waits or changed outcomes.

Use the existing signature-effect vocabulary only:

- `firstLight` for the first daily commitment and onboarding arrival.
- `contextLens` for capture or composer mode handoff.
- `cardMorphWarp` behind a row-to-detail transition.
- `clayPressBloom` for a significant press or selection.
- `completionBurst` and `dissolveAway` only after persisted completion.
- `triageSettle` beneath Inbox, Rescue, and repair decks.
- `taskLandingCaustic` where a block or kept task lands on the Plan canvas or the week, after the placement has persisted.
- `chartRevealSweep` when valid chart data first appears or its range changes.
- `evaInkReveal` for newly arriving Eva content.
- `journalMediaReveal` and `memoryDevelopReveal` for committed media and memories.
- `daypartBloom` and `daypartCrossDissolve` at semantic atmosphere changes.
- `healthSyncPulse`, `vitalOrbWarp`, and `fastingEmberRing` only for corresponding recorded state changes.
- `liquidGlassRefract` for approved dock, lens, composer, and hero-surface transitions.
- `heroGlassSettle` once, when a hero surface arrives or commits; never on scroll, and never while its content is still loading.
- `valueDrumWarp` only while a value tape is under the finger; identity at the centre detent and at rest.
- `paperGrain` as a static texture; it never animates.
- `ambientDrift` and `ambientBreath` as the ambient tier, subject to the budget above.

Mount effects on the decorative layer of the changing surface. Keep text, charts, evidence and sensitive content on stable planes. Boundary effects settle. Ambient scenery follows the visibility, comfort and power rules in [Motion budget](#motion-budget). If an effect becomes unavailable, preserve the state change and allow the next input immediately.

Reduce Motion is honoured the same way, and the system setting always wins (`MotionOverride.resolve`). LifeBoard's own motion setting can only ask for *less* motion: turning it off takes the complete Reduce Motion path everywhere at once, even when iOS Reduce Motion is off. It can never restore motion the system has reduced. Energy and thermal limits are never overridable — they are not comfort preferences.

### Accessibility and input

Every gesture has a visible control and VoiceOver action. Every control has a stable label, value, trait, and focus order. Support Dynamic Type, Bold Text, VoiceOver, Switch Control, keyboard navigation, pointer interaction, right-to-left layout, Reduce Motion, Reduce Transparency, Increase Contrast, and grayscale without changing task meaning.

Haptics confirm commit, selection, lift, threshold, settle, decline, and failure; they never carry required information. Preserve accessibility focus through morphs and route transitions. Motion, shaders, scenic art, transparency, and haptics are optional enhancements—the complete task must remain understandable and operable without them.

## Do's and Don'ts

- **Do** present one dominant decision; **don't** make unrelated modules compete at equal weight.
- **Do** use open canvas, rows, and negative space; **don't** wrap every section in a card.
- **Do** reserve raised clay for independent objects; **don't** nest cards or build glossy stacks.
- **Do** use Regular Liquid Glass for navigation, control chrome and floating widgets; **don't** stack glass surfaces or use glass for ordinary content.
- **Do** choose at most one hero. Keep ordinary content on paper or clay and reserve floating glass for independent surfaces.
- **Do** put glass on the decision and the controls; **don't** put it behind a chart, a table, an evidence list, prose, or an assistant message.
- **Do** keep the hero's glass and its opaque fallback identical in geometry and reading order; **don't** let a comfort or accessibility setting reflow the screen.
- **Do** use semantic colors and Dynamic Type; **don't** hardcode appearance, use light font weights, or shrink text to preserve a layout.
- **Do** keep copy personal, plain, and specific; **don't** expose internal terminology or narrate obvious interface state.
- **Do** distinguish zero, no record, stale, denied, unavailable, locked, offline, and failure; **don't** collapse them into a generic empty state.
- **Do** begin success feedback after persistence; **don't** simulate success with a delay or dismiss recoverable work.
- **Do** pair gestures with buttons, keyboard, and VoiceOver alternatives; **don't** make discovery or completion depend on gesture knowledge.
- **Do** use signature motion at meaningful boundaries, and bounded ambient motion within its stated budget; **don't** run an ambient loop you cannot bound, distort readable content, or animate every state change.
- **Do** honor comfort and accessibility settings without changing capability; **don't** make reduced effects feel like a degraded product.
- **Do** use SF Symbols or curated brand assets; **don't** use emoji as interface icons.
- **Do** preserve privacy in notifications, widgets, previews, and diagnostics; **don't** reveal Journal, health, audio, media, or assistant context outside its authorized surface.
- **Do** design iPad compositions for their window; **don't** stretch phone cards or fill extra space with more metrics.
- **Do** end consequential work with a clear receipt and Undo when supported; **don't** hide destructive consequences behind playful motion.


## Launch contracts (2026-09-28)

Seven rules every surface follows. They restate the principles above as checks, and `scripts/launch-contract-guardrails.sh` ratchets the mechanical ones.

1. **Mutation.** Persist, then success motion and `Haptic.commit`, then a receipt. A reversible change runs at once and offers Undo in a receipt that survives the screen closing; only an irreversible one (a permanent file delete, a watch capture, a memory wipe, rebuilding from iCloud) asks first, and says what is lost. A failure rolls back, plays `Haptic.fail`, and says what happened. A `catch` that returns silently from a mutation is a defect.
2. **Routing.** Opening a thing opens it on the current stack. Switching roots and pushing in one step uses `router.navigate(_:in:)`. Eva with context is a sheet (`router.presentEva(context:)`); the Eva root is for direct chat. Feature screens are typed `AppRoute`s, never an untyped `NavigationLink(destination:)`. Every notification, widget, and Live Activity carries a typed route that lands on its subject.
3. **Presentation.** Push for entities, a sheet for creating, editing, and quick logs, `lifeboardCover` for guided rituals with the composer and dock hidden. Non-editing surfaces close with **Close**; forms use **Cancel** and **Done**. Sheet detents never use a fixed height around Dynamic Type text.
4. **One name per concept.** "Where does this go" always uses the same words and symbols: Today, Later today, Tomorrow, Pick a day…, Someday, Let it go, Already done. The assistant is called by its persona name, "Eva" by default, never "EVA" in new copy.
5. **Voice.** Say what the thing does and what happens next. Reassurance ("not a score", "non-clinical") appears at most once on a screen, and only where a real worry exists. No raw enum values, identifiers, or storage terms in the interface. The full rules, budgets, and glossary are in [Voice and copy](#voice-and-copy-2026-09-28).
6. **States.** Loading, empty, filtered-to-nothing, denied, unavailable, and failed are different screens. An empty state offers one action and never shows a row of zeros. Unknown data is never drawn as 0.
7. **Motion and haptics.** Animation comes from `MotionProfile` / `.lifeBoardMotion`, haptics from `Haptic` intents. `completionBurst` marks completions only; a reversible log gets lighter feedback. One shared scenic clock slows between interactions and pauses when the scene is hidden.

## Voice and copy (2026-09-28)

LifeBoard writes like Things and Apple's own apps: terse, neutral, confident. Calm and non-judgment come from what the text leaves out, not from saying so. `scripts/check_launch_contracts.rb` ratchets the word lists below; `copy_inventory.rb` measures the rest.

### Principles

1. **Label, don't narrate.** Name the thing or the action. Never describe what the interface is doing or why it exists.
2. **One idea per line.** A subtitle must add something the screen doesn't already say. If it restates the title, delete it.
3. **Facts over feelings.** "3 left today", not "Your day is carrying some pressure". Numbers, times, and names do the warm work.
4. **Non-judgment by omission.** No "missed", "failed", or "overdue", and no "not a verdict" either. The shame and causal word lists in the tests still apply.
5. **Warmth is budgeted.** The daypart greeting, the Close the day completion line, the first-run welcome, and Eva's persona voice in chat. Everything else is neutral.
6. **Reassurance at most once per screen**, only where a real worry exists: privacy at the point of consent, and "not medical advice" once in Health.
7. **The person's words, not the system's.** No storage, model, or pipeline vocabulary.

### Budgets

| Element | Budget | Form |
|---|---|---|
| Screen or nav title, section header | ≤ 3 words | Noun: "Habits", "Close the day" |
| Button, menu item, swipe action | ≤ 3 words | Verb first: "Add task", "Move to Tomorrow" |
| Row label | ≤ 4 words | Noun |
| Subtitle, support line, footer | ≤ 10 words, one sentence | Optional, and absent by default |
| Placeholder | ≤ 3 words | Noun or example, never a question: "Task name" |
| Empty state | Title ≤ 5 words, optional body ≤ 10, one action | "No habits yet" · New habit |
| Error | "Couldn't {verb} {object}." plus a fix of ≤ 8 words | "Couldn't save routine." · Try again |
| Confirmation | Title is the question; a message only when something is lost (≤ 15 words); the destructive button repeats the verb | Irreversible actions only (contract 1) |
| Receipt | ≤ 6 words, past tense, plus Undo | "Moved to Tomorrow" · Undo |
| Notification | Title is the subject (the task or habit); body is one line of ≤ 12 words with a time or count | "Write spec" / "Due 3:00 PM" |
| Permission string | One sentence, ≤ 20 words | "LifeBoard uses X to Y." |
| Accessibility label, hint | Label is a noun with no role word; a hint only when the result isn't obvious (≤ 6 words, "Opens…") | Never "Double tap to…" |
| Loading | Nothing, or "Loading…" | Never narrated |

### Mechanics

- **Sentence case** for everything inside the app, including buttons, alerts, and notifications. Title Case only where iOS lists our names beside other apps' names: widget gallery names, App Shortcut titles, and Control Center controls. No uppercase for emphasis.
- **Punctuation.** "…" (never "..."), curly quotes, no em dash inside a sentence ("—" stands only for a missing value), no exclamation marks except the Close the day celebration. Titles and buttons take no period; sentences in bodies and footers do.
- **Numbers.** Digits, catalog plural variants (never "day(s)"), durations through `LifeBoardDuration` ("15 min"), and relative dates when near.
- **Person.** Address the person as "you". The app never says "we", names itself only in permission strings and settings footers, calls the assistant by persona name without a pronoun, and never says "Please".
- **Filler to cut:** just, simply, easily, really, actually, right now, in one place, so you can, Here's.

### Glossary

Extends contract 4. Shared words live in `LifeBoardGlossary.swift`.

| Concept | Say | Don't say |
|---|---|---|
| Assistant | Eva, or the persona name | EVA, Cloud EVA, Offline EVA, Luna, chief of staff, executive assistant |
| Where Eva runs | "Eva runs on" Cloud / This iPhone | provider, model names outside Models |
| A to-do | task | item, thing, commitment |
| Where tasks wait | Inbox, Today, Backlog, Someday | board, surface, slate, queue |
| Where it goes | Today, Later today, Tomorrow, Pick a day…, Someday, Let it go, Already done | Carry, Release, Defer, Drop, set aside |
| Recurring behavior | habit | behavior loop, ritual, rhythm, cue |
| Stopping a behavior | quit habit: clean days, slip | quiet tracking, lapse, relapse |
| Multi-step sequence | routine | Shutdown as a separate name |
| Timed work | focus session: Start focus, Focus done | focus block, focus window |
| Calendar time | time block | window, slot |
| Daily bookends | Start the day, Close the day, Day closed | Put the day down, Day close, Shutdown |
| Weekly | Plan week, Review week, Weekly reset (the guided flow) | Close the week, Weekly takeaway |
| Journal | entry; a quick mood log is a check-in | moment, line, signal, honest note |
| Reminders | reminder | nudge |
| Why something is suggested | Why?, "Based on 14 days" | evidence, grounded |
| Unfinished from earlier days | from earlier, "3 days old" | overdue, late, behind |
| Gamification | XP, levels, badges, on gamification surfaces only | wins, momentum in widgets and notifications |

### Words the lint rejects in string literals

- **voice-smell:** gentle, gently, calm, calmer, quiet, quietly, honest, softly, breathe, room to, still counts, when you're ready, whenever you, no pressure, nothing to force, intentional, meaningful, deliberately, one small, tiny, Let's, journey, seamless, effortless, empower, Here's, you've got this.
- **disclaimer:** not a verdict, not a score, never a grade, without judgment, without blame, LifeBoard never, LifeBoard does not, non-clinical, not a diagnosis.
- **ui-jargon:** canonical, evidence, bounded, deterministic, denominator, sidecar, projection, tombstone, idempotent, grounded, non-authoritative, pseudonymous, billable, provider, occurrence, ledger, MLX, Cloudflare, Luna, chief of staff, behavior loop.
- **Mechanics:** "..." and "EVA" inside a literal.

LLM prompt files are exempt: they instruct a model, not a person.

## Adaptive Depth

LifeBoard uses a single valley to orient people across the app. The sun, moon,
clouds and reflected light can change without moving the interface. Illustrated
objects give a feature a recognizable silhouette. A plant, notebook or cup is
decoration. It must never imply a recorded event, progress, mood or health state.

### Composition and materials

1. **Keep the valley recognizable.** Dawn, morning, midday, golden hour, twilight
   and night share one orthographic view. Preserve the horizon, shoreline and
   leading reading field. Let distance soften contrast in the mountains. Keep
   the strongest glints around the celestial body and its reflection.
2. **Ground each subject.** Use rounded forms, restrained variation in roughness,
   directional highlights and visible contact shadows. Leave space around the
   tallest object and the shadow at the base. A clipped shadow makes the object
   appear to float. Check the silhouette at card size in both appearances.
3. **Protect the reading field.** A stable wash separates the sky from native
   content. Use the trailing edge for illustration. Mirror directional framing
   in right-to-left layouts. Daypart can influence the canvas and highlights.
   Semantic text, status, chart and persona colors keep their own roles.
4. **Keep effects inside the scene.** Bloom belongs to highlights in the
   landscape. Temporal sampling and motion blur end at the landscape boundary.
   Avoid full-window filters, refraction of labels and scroll blur on charts.
   A light change must never restart a transition or alter layout.

### Placement by task

The values below multiply the shared drift amplitude. They come from
[AtmospherePlacement](LifeBoard/Foundation/Design/AtmospherePlacement.swift).
A smaller value leaves the reader a steadier reference. Placement stays distinct
from the chosen level of visual detail.

| Surface | Drift | Composition and interaction |
|---|---:|---|
| Home | 1.00 | Keep a clear flight path near the greeting, a top-trailing disc and a visible reflection below the cards. Use the landscape as the single illustration. Give actionable work the first available space. |
| Plan | 1.00 | Leave the sky at the header. Keep times, event edges, the current-time line and drag targets fixed to the native schedule. |
| Track and Insights | 1.00 | Use an illustrated header to identify the area. Give history, chart axes, sources and evidence a stable field. |
| Eva | 0.70 | Use the smaller disc and a desk illustration in the welcome state. Keep privacy choices and the composer legible. Messages, selection, citations and receipts use stable native surfaces. |
| Secondary screens | 0.55 | Offset the celestial anchor by 14% of scene height. Suppress flock and stars, and leave space for the toolbar and back affordance. |
| Focused presentations | 0.26 | Simplify the sky and keep editing, confirmation and dismissal independent of the backdrop. |
| Onboarding | 1.00 | Suppress flock and stars on scenic onboarding surfaces. Where the welcome movie owns the background, the Life Map moves only in response to interaction. |

### Motion budget

- Share one window-local clock. Use elapsed time for clouds, the small change
  in the birds’ posture, celestial drift and the water response. Scrolling
  changes parallax. A tap may briefly disturb the reflection. Neither action
  may delay the native control or create a new repeating timer.
- Request 30 Hz on interactive roots. After five quiet seconds, use the
  45 ms Depth interval. Simplified placements can start at that interval.
  Continuous motion has no 20-second cutoff. Sample lighting for illustrations
  and glass at most twice a second. Use a single latest waiting pose when
  the compositor is busy.
- Target at least 20 completed scene frames per second during normal Depth
  idle checks. Check complete five-second windows and the largest gap separately.
  Investigate any gap over 100 ms even when the mean passes. The [timing
  protocol](docs/design/blender/idle.md) separates simulator completion,
  visible changes in recordings and on-device presentation.
- Atmosphere requests 20 Hz at idle. Low Power Mode and streaming Eva replies
  use the lighter 10 Hz path when motion is allowed. Pause continuous work
  for Still, Calm, effective Reduce Motion, disabled motion, serious or critical
  heat, inactive windows and covered scenes. Respect any saved visual detail
  when conditions improve.

### Ambient illustration contract

Home tiles and their gallery previews use native text and controls on Liquid
Glass over the shared landscape. Keep personal photos, real data graphics and
functional symbols. Do not mount decorative scenes in these tiles. Use a solid
surface for increased contrast or reduced transparency.

A closed day needs one status line with its rhythm. Show Up next only for a
live or upcoming timed item. Keep untimed tasks in Today. Remove confirmed
empty automatic queues before layout. A pinned empty queue keeps a compact
action. Retain data errors, protected states, Undo, and all customization
controls. Refresh hidden placements so new work can bring them back.

Other illustrated surfaces can use the paired subjects and feature panoramas from the
[Blender artwork library](docs/design/blender/README.md). Content establishes
the minimum height. Fit the object group and its grounding shadow inside the
available bounds, mask toward the reading edge and clip to the owner. Never
reserve a footer or a permanent empty text column for the art.

Suppress decorative card imagery at accessibility text sizes, under Reduce
Transparency or Increase Contrast, and for private, unavailable or unresolved
content. Supported user media takes precedence. Keep native text, action order,
focus, dismissal, and the ability to retry identical in every material state.

For a new surface, review [current screen captures](docs/design/blender/current/README.md)
and follow the [card and header guide](docs/design/home-cards/IMPLEMENTED_DESIGN_SYSTEM.md).
Check the route with and without content, in both appearances, with long
translations, the keyboard, increased text size and motion disabled. Compare
the settled frame and the moving scene from the same position. Record any
outstanding [hardware and accessibility checks](docs/design/blender/validation.md)
separately from visual approval.
