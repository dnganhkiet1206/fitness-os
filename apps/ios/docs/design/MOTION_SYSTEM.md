# ASCND Motion System

- **Status:** DRAFT — Phase 1 (research) deliverable for the Motion Intelligence mission. Design spec, not implementation. No code changed.
- **Date:** 2026-11-30. Base: `origin/native/ios-rewrite` @ `725cd1bf`.
- **Companion:** `apps/ios/docs/research/MOTION_INTELLIGENCE_RESEARCH.md` (evidence, sources, dependency decisions).
- **Direction:** Apple × Grok — Apple precision / continuity / restraint / natural physics; Grok responsiveness / fluid state changes / dynamic feedback. ASCND-native; never copy another app's visual identity.
- **Constraints (hard):** Community FROZEN (Kiệt 29/11) — out of scope. RN DROPPED (ADR-0004). No private Apple APIs, no undocumented selectors, no method swizzling, no `_UIPortalView`. Min deployment iOS 18, Swift 6.

## 1. Principles

1. **Motion explains, never decorates.** Every animation must answer a user question: *what changed, where did it go, what happens next?* If it answers nothing, delete it. (HIG Motion.)
2. **Start instantly, finish quickly.** The response to a touch begins in the same frame as the touch — press scale + haptic fire on touch-down, not on action completion. Nothing the user waits on lasts longer than ~500ms; nothing frequent lasts longer than ~320ms.
3. **Restraint is the brand.** One ambient glow. No bounce on every control, no pulsing, no particles on routine actions, no entrance animation on every return to a screen. A screen the user visits ten times a day should feel still; only the thing that changed should move.
4. **Physics, not keyframes, for anything the finger touches.** Springs preserve velocity when retargeted; timed curves don't. Anything gesture-adjacent (press, drag, sheet, zoom) is a spring. Timed easing is for state changes the finger doesn't drive (fades, counters, progress fills).
5. **Continuity over novelty.** Navigation keeps the user's mental map: the thing tapped becomes the thing opened (zoom), the thing dismissed returns to where it came from (reverse zoom / slide down from where it slid up). Never teleport content.
6. **Motion is optional, always.** Reduce Motion collapses everything to opacity fades. Motion is never the only channel for information — every animated change has a text or haptic equivalent.
7. **Celebration is earned and brief.** Achievement motion exists only at genuine milestones (goal completed, workout completed, achievement unlocked), lasts 350–500ms, plays once, and never blocks input.
8. **Consistency beats cleverness.** Same action, same motion, everywhere. A button press feels identical on Today, Nutrition, and Progress. Novel motion is a bug until it is a system decision recorded here.

## 2. Motion tokens

All durations in seconds. Tokens live in `DSMotion` (`Packages/ASCNDKit/Sources/ASCNDDesignSystem/DSMotion.swift`) — see §7. Values are **starting targets from the mission brief**, tuned against the existing codebase (`DSMotion.transitionDuration 0.25`, `pressDuration 0.1`, `TodayPressStyle` spring 0.28/bounce 0.25, `TodayEntrance` 0.55 smooth, scrim 0.18 easeOut) and corroborated by an independent third-party reference (Strava design-token doc: 120ms fast / 220ms base). They are **targets, not measurements** — the foundation phase must measure press-to-feedback latency and frame rate on a real device and tune from there.

| Token | Value | Curve | Use |
|---|---|---|---|
| `press` | **0.10–0.14** (default 0.12) | `.spring(duration: 0.28, bounce: 0.25)` for scale; opacity linear | Press down/up on any button/card. Existing `pressDuration 0.1` stays; the 0.28 spring is the *settle*, the 0.12 is the *response*. Scale 0.97, opacity 0.85 (existing `TodayPressStyle`). |
| `selection` | **0.14–0.20** (default 0.16) | `.smooth(duration: 0.16)` | Segmented control, picker, list selection, tab switch highlight. No scale — opacity/position only. |
| `fastState` | **0.16–0.22** (default 0.20) | `.smooth(duration: 0.20)` | Toggle on/off, favourite/check fill, badge count change, small state flips. |
| `standard` | **0.22–0.32** (default 0.25) | `.smooth(duration: 0.25)` | Default transition: card expand/collapse, section show/hide, content swap. Existing `transitionDuration 0.25` becomes this token. |
| `modal` | **0.25–0.40** (default 0.32) | `.smooth(duration: 0.32)` | Sheet / full-screen cover content settle (system drives the sheet itself; this is the content inside). |
| `emphasis` | **0.35–0.50** (default 0.45) | `.spring(duration: 0.45, bounce: 0.3)` or `PhaseAnimator` | Celebration beats, ring-close, achievement reveal. Plays once. Never on a frequent action. |
| `entrance` | **≤ 0.55 total** | `.smooth(duration: 0.55)` | **First entry only** to a screen: fade + blur 6 + 14pt rise, staggered 0.05s per item, capped at 4 items (existing `TodayEntrance`). Never replayed on return. Reduce Motion: fade only. |
| `scrim` | **0.18** | `.easeOut(duration: 0.18)` | Status-bar scrim / overlay fade (existing value, kept). |
| `count` | **0.30–0.50** | `.contentTransition(.numericText())` + `.smooth(duration: 0.4)` | Counting numbers: XP, calories, streak, weight. Value changes animate the digits, not the view. |
| `ringFill` | **0.60–0.90** | `.smooth(duration: 0.8)` | Ring/gauge fill on first appearance of the day (readiness, activity rings). Once per session, not per return. Reduce Motion: jump to final value with a fade. |
| `drag` | interactive | `.interactiveSpring()` | Drag-driven: rest-timer scrub, sheet drag, zoom transition. Follows the finger; spring settles on release. |

### Tuning notes

- **Press (0.10–0.14):** below ~100ms the press feels dead (no visible response); above ~140ms it feels laggy. 0.12 is the centre. The spring settle (0.28) may outlast the response — that is fine, the finger has already had its answer.
- **Standard (0.22–0.32):** 0.25 is the existing codebase value and the centre of the band. Use 0.22 for small swaps, 0.32 for large content changes. Never exceed 0.32 for a routine transition.
- **Emphasis (0.35–0.50):** the only band allowed above 0.32, and only for earned moments. If an emphasis animation fires more than a few times per session, it is misclassified — demote it to `standard`.
- **Entrance total ≤ 200ms of *stagger* + 0.55s duration** is the existing `TodayEntrance` contract; the stagger budget (4 × 0.05) is a cap, not a target — fewer items, less stagger.
- **No token above 0.55s** for any UI feedback. Ambient/glow drift (if ever used) is the sole exception and must be near-imperceptible.

## 3. Haptic semantics

One map, trigger-driven, via SwiftUI `.sensoryFeedback`. No `UIImpactFeedbackGenerator` / `UINotificationFeedbackGenerator` calls in views. Haptics always accompany a visual change; never the sole signal. No haptics on scroll, on list appearance, or on every state change.

| Event (mission §7.1) | Feedback | Trigger | Notes |
|---|---|---|---|
| button (press) | `.sensoryFeedback(.impact(weight: .light, intensity: 0.5), trigger:)` on touch-down, or `ButtonStyle` press | press state change | Light + short. If the button also navigates, the haptic fires on press, not on arrival. |
| selection | `.selection` | selection value change | Pickers, segmented controls, list selection. The system default; do not add a second haptic. |
| tab | `.selection` | tab selection change | Same as selection. Tab bar switches get no impact — they are selections, not impacts. |
| toggle | `.sensoryFeedback(.impact(weight: .light, intensity: 0.6), trigger:)` | toggle value change | One tick. The switch's own visual flip is the primary feedback. |
| snap (drag snap / detent) | `.alignment` | snap-point crossing | Rest-timer scrub detents, sheet detent changes, slider snap points. |
| workout started | `.start` | workout state → active | Marks a beginning. Distinct from a button press — the user should feel the session *start*. |
| set completed | `.sensoryFeedback(.impact(weight: .medium, intensity: 0.7), trigger:)` | set counter increment | A firm tick: work done. Not `.success` — the workout isn't over. |
| rest completed | `.sensoryFeedback(.impact(weight: .medium, intensity: 0.8), trigger:)` + optional `.success` if the next set auto-starts | rest timer → 0 | The "go" signal. Must be noticeable with the phone face-down — pair with a visual banner, not sound alone. |
| workout completed | `.success` | workout state → finished | The completion signal. Reserved for real completion. If a custom AHAP pattern is ever authored, this is the one event it replaces (see §3.1). |
| goal completed | `.success` | goal progress → 100% | Same weight as workout completed; if both fire at once (goal completes *in* a workout), fire once, not twice. |
| XP / coin | `.sensoryFeedback(.impact(weight: .light, intensity: 0.4), trigger:)` | XP/coin value change | Light tick with the counting animation. Never a success — earning 10 XP is not finishing a workout. |
| achievement | `.success` + emphasis animation (§2) | achievement unlocked | The biggest moment: success haptic + 350–500ms celebration, once. |
| validation error | `.error` | validation failure | Shake animation (`.shake` via `KeyframeAnimator`) + error haptic + message. All three, together, once per failure. |
| destructive | `.warning` | destructive action confirmed | Warning *before* the destructive result lands (on confirm), not after. The result itself gets no extra haptic. |

### 3.1 Custom patterns (Core Haptics / AHAP) — reserved, not Phase 1

- At most **one or two** custom patterns, authored as **AHAP files** in the bundle (reviewable in PRs), played via Core Haptics.
- Candidate: a distinct "workout completed" pattern (e.g. success + a short double-tap tail) — only if user testing shows `.success` is indistinguishable from goal-completed in practice.
- Custom patterns need real-device verification (haptics don't play in the simulator) and a Reduce Motion / haptics-off fallback (visual only).
- Do not author custom patterns until the `.sensoryFeedback` map above has shipped and been lived with.

### 3.2 What gets no haptic

Scroll position changes, list item appearance, screen entry, tab bar badge updates, background sync completion, coach message arrival, ambient/glow changes, any repeating/looping event. If in doubt, leave it out — a missing haptic is invisible; a wrong one is annoying.

## 4. Navigation transition rules

- **Default push** (system): moving between screens in a flow (Today → workout detail, Progress → history). No customisation.
- **Zoom (`.navigationTransition(.zoom)`)**: only where a real source view exists and the destination is *that thing, bigger* — card → detail, thumbnail → viewer, ring → readiness detail. Requirements: stable model ID (never an array index), `@Namespace` shared by source and destination, source marked with `.matchedTransitionSource(id:in:)` (existing `ZoomSource` / `todayZoom` helpers). Reduce Motion: the system degrades zoom to a fade automatically — do not add a manual fallback.
- **Crossfade (`.navigationTransition(.crossFade)`)**: same-level swaps where there is no spatial relationship — e.g. switching between two views of the same data (day/week), or a detail screen replacing another detail screen.
- **When zoom is NOT appropriate:** lists where the tapped row has no visual counterpart on the destination; modal/sheet presentations (system sheet transition instead); any navigation from a button with no visible source rect; tab switches (selection, not navigation); navigation triggered programmatically without a user tap on a visible element.
- **Sheets / full-screen covers:** system presentation transition only. Content inside settles on the `modal` token (§2). No custom sheet animator in Phase 1.
- **Interruptibility:** never gate a push/pop on "is a transition running"; never keep transition state that other code depends on; lifecycle cleanup (if any) goes in `viewDidAppear` / `viewDidDisappear`. This is Apple's fluid-transition guidance and the reason `RootSwipeGuard` exists — new zoom pairs must be tested against the root pop-gesture behaviour (swipe-back at root after a zoom close).
- **Back gesture:** the system edge-swipe / full-screen pop is the back gesture. Do not add custom back-swipe recognisers. Do not disable the pop gesture except where `RootSwipeGuard` already does (root only).

## 5. Interaction patterns

> Categories below cover mission §6 (Buttons, Cards, Toggles and selections, Progress indicators, Text and numeric changes, Loading and errors), extended with Navigation, Entrance, Celebration, Validation error, Scroll, Gesture/drag, Coach/Koa, and Empty states where the app needs them.

| Category | Pattern | Tokens | Haptic |
|---|---|---|---|
| **Press** (buttons, cards, list rows) | Scale 0.97 + opacity 0.85 on touch-down; spring settle on release. `TodayPressStyle` is the reference. | `press` | button (§3) |
| **Selection** (segments, pickers, tabs, list select) | Indicator slides/fades to the new selection; content crossfades. No scale. | `selection` | `.selection` |
| **Toggle / switch** | Thumb slides on `fastState`; track colour follows. No bounce. | `fastState` | toggle (§3) |
| **State change** (favourite, check, log-a-glass) | Icon fills + count ticks in the same frame as the tap. Optimistic: animate immediately, sync in the background. Never wait for the server. | `fastState` + `count` | toggle / XP tick as applicable |
| **Navigation** | §4. | `standard` (push) / zoom | none on arrival; button press haptic on departure |
| **Entrance** (first entry only) | Fade + blur 6 + 14pt rise, staggered ≤ 4 items, total stagger ≤ 200ms. Never on return. | `entrance` | none |
| **Progress fill** (rings, gauges, bars) | Fill animates to the value on first appearance of the session; later updates animate the delta only. | `ringFill` / `standard` | none (progress is visual; completion events get their haptics per §3) |
| **Counting numbers** (XP, calories, streak) | Digits roll via `.contentTransition(.numericText())`. | `count` | XP tick (§3) |
| **Celebration** (goal/achievement/workout complete) | `PhaseAnimator` beat: scale pop → settle + symbol bounce + optional confetti (native `Canvas`, one burst, capped particles). Once, 350–500ms, input never blocked. | `emphasis` | `.success` / achievement (§3) |
| **Validation error** | Field shakes (`KeyframeAnimator`, small amplitude, 2–3 oscillations) + message fades in + error haptic. Once per failure. | `fastState` | `.error` |
| **Loading / skeleton** | Skeleton shimmer on content-shaped placeholders only; no spinners on top of content. Content replaces the skeleton with a `standard` crossfade; never animate the skeleton itself into the content. | `standard` | none |
| **Scroll** | Content moves with the finger (no animation); chrome (tab bar, bottom bars) shrinks on scroll-down, expands on scroll-up (Apple Music lesson). No haptics on scroll. | drag / `standard` | none |
| **Gesture / drag** (rest-timer scrub, sheet drag, swipe actions) | View follows the finger 1:1; on release, `.interactiveSpring()` settles to the nearest detent; snap points fire `.alignment`. | drag | snap (§3) |
| **Coach / Koa** | Expression/pose changes map to app state via `PhaseAnimator`/`KeyframeAnimator` on the Canvas renderer; idle motion is subtle and stops when off-screen. Koa never blocks input; Koa reactions are deliberate, never random. | `fastState` / `standard` | none (Koa is visual; the underlying event carries the haptic) |
| **Empty / zero states** | Fade in once. No looping illustration, no bouncing arrow pointing at a button. | `entrance` | none |

## 6. Accessibility fallbacks

- **Reduce Motion on:** every token collapses — press/selection/state/navigation/entrance/celebration become opacity fades only (via `DSMotion.animation`, which returns `nil` → no animation, i.e. instant state change; for entrance, fade only). Zoom → system fade. Ring fill jumps to the final value with a fade. No looping, no particles, no shake (validation error: message + haptic only, no shake). Implementation: all animation call sites read `@Environment(\.accessibilityReduceMotion)` and pass it to `DSMotion.animation` — the existing pattern, extended to every new call site.
- **Reduce Transparency on:** glass/material surfaces become solid (`DS.Color.background`); motion work introduces no new translucent surface without its solid fallback (existing `TodayGlass` / `DSCard` pattern).
- **VoiceOver on:** animated/decorative views (`Koa`, celebrations, glow, confetti) are `accessibilityHidden(true)`; every state change they illustrate also exists as text (label/value). Focus never moves because of an animation; entrance animations must not move a focused element. Test with VoiceOver on the foundation-phase screens.
- **Dynamic Type:** animations must not clip/overlap at XXXL. Entrance offsets are small (14pt) and targets are settled before hittable (Maestro #801 lesson). Count animations use tabular figures so digits don't reflow.
- **Differentiate Without Colour:** readiness/ring/goal states use colour + number + label, never colour alone; animation is never the sole differentiator.
- **Haptics off / no Taptic Engine:** nothing is lost — every haptic accompanies a visual change (§3).
- **Motion sensitivity:** no sustained oscillation/pulsing on primary UI; no autoplay of large moving areas; no parallax moving content under the finger. If a design proposes a breathing/pulsing loop, it needs an explicit exception recorded here with a Reduce Motion behaviour.
- **Verification:** every screen touched by the motion phases goes through the existing a11y audit (`KoaAccessibilityAuditTests`, `performAccessibilityAudit()`); a motion pattern ships only if the audit is clean on that screen.

## 7. Implementation conventions

- **Where tokens live:** `DSMotion` in `Packages/ASCNDKit/Sources/ASCNDDesignSystem/DSMotion.swift`. Add: `enum` cases / static lets for each token in §2 (durations + the `Animation` values), a `DSHaptics` map (event → `SensoryFeedback` + trigger key), and view helpers. `DSMotion.animation(_:reduceMotion:)` remains the single Reduce Motion gate — everything funnels through it.
- **Naming:** tokens are lowercase nouns (`press`, `selection`, `fastState`, `standard`, `modal`, `emphasis`, `entrance`, `scrim`, `count`, `ringFill`, `drag`). View helpers are `ds`-prefixed (`dsAnimation`, `dsPress`, `dsEntrance`). Haptic triggers are named after the §7.1 event (`workoutStarted`, `setCompleted`, …).
- **No broad implicit animations.** Always value-scoped: `.animation(token, value:)` or `withAnimation(token) { … }`. Never bare `.animation(_:)` without a value. Never attach an animation to a container that owns many children "just in case".
- **Interruptible animations.** Prefer springs for gesture-adjacent motion; use `withAnimation(_:completionCriteria:_:completion:)` (iOS 17+) where completion matters, and handle the `.logicallyComplete` vs `.animating` distinction — never assume a completion block means the user saw the end state. Never block input on an animation; never disable a button "until the animation finishes" unless the action itself is genuinely in flight.
- **One animation per state change, at the lowest view that owns the change.** If a card's content changes, animate the content, not the card and the list and the screen.
- **Migrate, don't fork.** `TodayPressStyle`, `todayEntrance`, `todayZoom`, `StatusBarScrim` migrate onto the §2 tokens with identical behaviour unless a token deliberately changes a value — and then the change is recorded in this doc's changelog (below) with a reason.
- **No new runtime dependencies** in the foundation phase (research doc §2.3). Copy-paste of individual MIT-licensed effect files (e.g. from SwiftUI-Motion-Library) is allowed only with the license header kept, attribution recorded in the file, and adaptation to ASCND tokens — never a verbatim dump of another app's visual identity.
- **Tests:** token values get unit tests in `ASCNDKit` (durations in range, springs constructible, haptic map covers all 14 §7.1 events). Motion behaviour gets snapshot coverage where it changes layout (existing `KoaSnapshotTests` pattern) and a11y-audit coverage (§6). Simulator QA per AGENT_SESSION §6: walk the flow, screenshot, verify on light/dark + XXXL.
- **Plan-first.** Per the 2026-11-17 rule, each implementation phase presents its plan to Kiệt before starting. This document is the plan's design reference, not an authorisation to build.

## Changelog

- **2026-11-30 (Phase 4 — Koa + rewards):** Koa scenes + rewards rewired onto tokens and the semantic haptic map. Task 1 (scene motion): bedroom lamp dim now uses token `standard` (0.25s, same duration as the hand-written easeInOut); `KoaBedtimeActor` TimelineView now also pauses when the app leaves the foreground (KOA-T11) — it previously ran 60fps in the background until the scene clock expired (shot is a pure function of wall-clock time, so pausing only freezes redraws). Everything else reviewed and left alone: room hero (30/60fps, off-screen + RM + background pause), bedroom breathing (24fps, plan built outside TimelineView), rest/reaction/pull/repair scenes; no frame-plan or identity-key change, no new entrance on scene return. Deliberately NOT tokenised (RM fade-only intent would break under the token gate, which returns `nil` → instant): `MascotRoomView` open/close panel (0.15s/0.25s easeOut paces the documented RM opacity fade), `KoaPeekHost` Reduce Motion branches (0.2s fades), `KoaTierText` one-shot 0.9s tier ring (no token fits; already RM-gated), `ShopView` compact header (`.snappy`, no token equivalent). Task 2 (Koa haptics): `CelebrationOverlay` award `.success` → `.dsHaptic(.achievement)`; `KoaPeekHost` `.success` → new pure `DSHaptics.peekFeedback(allDone:)` (`.goalCompleted` only when all quests are done, `.xpCoin` otherwise) on a `peekTick` that increments only in `present()` — the old trigger `showing?.id` also fired `.success` when the card dismissed; bedroom lamp `.selection` → `.toggle`; Koa poke impact light 1.0 → `.button` (light 0.5); sheet taps + room board stat → `.dsHaptic(.selection)`; room DEBUG chip → `.toggle`. Left raw with reasons: `ShopView` bought stays `.success` (completed purchase is a real completion; no `DSHapticEvent` covers buying — `.achievement` would mislabel it); `KoaPullScene` tug stays `.impact(.medium)` (automatic scene beat; no event covers it). `KoaHapticPlayer` untouched as the single owner of Koa timeline haptics (verified: exactly two `play()` call sites + `restFinished()` from `ASCNDApp`); rest-finished path untouched. Task 3 (rewards): award card entrance easeOut 0.26s → `standard`; record celebration fade 0.22s → `standard`, Koa pop spring → `emphasis` (keeps 0.09s delay; less bouncy than the old damping 0.55); peek present 0.5s spring → `emphasis` (0.45s, same bounce), dismiss easeIn 0.3s → `standard`; Today coin burst `.xpCoin` now gated to fire only on appearance (it also fired when the burst cleared). No haptic added to `RecordCelebrationView` on purpose: it only renders over `ManualLogView`, which already fires `.workoutCompleted` (`.success`) on save — a second `.success` would double-buzz. No economy / Gains / XP / reward-rule / claim change. Task 4 (deprecated initializers): `KoaHapticPlayer`'s view-less `UIImpactFeedbackGenerator(style:)` / `UINotificationFeedbackGenerator()` ARE deprecated in iOS 27 per Apple docs (replacement `init(style:view:)`), but migration is NOT done — the player is view-less and static, `restFinished()` is called from `ASCNDApp` with no view at all, per-view instances would break the shared 5s `lastRestGo` guard, `sensoryFeedback` has no `.soft`/`.rigid` equivalents and is OS-softened rather than fully suppressed under Reduce Motion. Assessment + follow-up recorded in the file header; needs Xcode 27 to confirm warning behaviour (NOT RUN here). Tests: `DSHapticsTests.peekFeedbackSplitsMilestoneFromRoutineCoin` covers the new pure helper; no other new pure logic (view-layer only). `CONSTRAINTS_AND_DEFERRED.md` not updated — no listed item was touched.
- **2026-11-30 (Phase 3, Task 4 — Fuel + Progress):** Nutrition + Progress rewired onto tokens and the semantic haptic map. `SegmentPressStyle` migrated to `DSPressEffect` with identical feel (scale 0.95 anchored, spring 0.22/bounce 0.3, no opacity change). ProgressHero entrance now uses token `entrance` (smooth 0.55s, was spring 0.42s/bounce 0.2; stagger 0.09/step kept; RM now instant, was 0.25s fade). Gains chart expand, KoaLabCard expand, MealSuggestCard and ScanFood disclosures, Diary/LogMeal/WeeklyReview transitions use `standard`; LogMeal panel-in uses `modal`; NutritionTodayCard ring first fill uses `ringFill` (0.8s, was easeOut 0.8s — same duration) and later fills use `dsFillDelta`; ActivityRings draw-on uses `ringFill` (0.8s + 0.3s delay, was 1.4s timing curve — visibly faster, needs Kiệt's eye on simulator); WaterCup/Supplements/ReadinessGauge fills use `dsFillDelta`; counts (water totals) use `count`. Haptics: all `.selection` sites now `.dsHaptic(.selection)`; quick-add water, grocery add, ProgressHero segment tap and NutritionTab water tap now `.button` (light 0.5, was light 1.0); the exercise favourite star now `.toggle` (was `.selection` — a state change per §5, not a list selection). K3 Gains chart: expand was already instant under Reduce Motion; the VoiceOver hint "Chạm để xem biểu đồ" (`gains.projection.hint`, vi/en/es) was already present — verified, not added.
- **2026-11-30 (Phase 3, Task 1 — Today):** Today rewired onto tokens: entrance/scrim use `DSMotion.entrance`/`scrim`; text swaps, card state changes, dismissals and the logo crossfade use `standard`; counts use `count`/`dsCount`; tube fills use `dsFillDelta`; OverloadStack drag settle/enter uses `drag`, fly-out uses `fastState`, RM swap uses `selection` via the token gate. Deliberate value changes (feel to verify on simulator): Koa speech swap 0.45s → 0.25s; next-quest spring 0.6s → 0.25s; tube fill spring 0.7s → 0.25s; DayCard/Coach counts 0.6s → 0.4s; Top logo crossfade 0.3/0.35s → 0.25s; entrance + OverloadStack swap under Reduce Motion now instant (was 0.55s fade / 0.2s crossfade). Haptics: water tap + pull-to-refresh now `.button` (light 0.5, was light 1.0); coin burst now `.xpCoin` (light 0.4, was `.success`); card-stack swipe stays `.selection`. Layout, colours and content unchanged.
- **2026-11-30 (Phase 1 draft):** initial version. Tokens are starting targets from the mission brief, tuned to existing code values; not yet measured on device. §5's category list is provisional pending confirmation of the mission's §6 categories. Haptic table covers the 14 events named in the mission §7.1 as given in the task brief.
