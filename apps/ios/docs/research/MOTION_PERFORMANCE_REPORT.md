# Motion Intelligence — Performance Report (Phase 6)

- **PR:** #1061 (`agent/c/motion-intelligence` → `native/ios-rewrite`)
- **Date:** 2026-11-30
- **Author:** C (Phase 6 validation)
- **Scope of the mission:** Phases 0–5, diff `60f5d690..HEAD` (86 files, +1579/−253 lines at the Phase 5 head; Phase 6 adds one deletion + docs)

## 0. Honest headline: no measurements exist

**No frame times, no FPS, no CPU/memory numbers exist for this mission, and none were
possible on this VM.** The validation machine has no Xcode, no simulator, no device, and no
Instruments. Nothing in this report is a measured result. What follows is (a) a
construction argument for why the changes cannot regress performance by design,
(b) the CI evidence that does exist, (c) the exact checklist that still has to run on
simulator/device, and (d) the known feel risks.

## 1. What the mission changed

Phases 2–5 rewired animation and haptic call sites onto a token system; they did not
change what the app computes, fetches, or renders:

| Phase | Change (mechanics only) |
|---|---|
| 2 — foundation | New pure values: `DSMotion` tokens (`DSMotionTokens` durations), `DSPressStyle`/`DSPressEffect`, `DSHaptics` semantic map + `.dsHaptic`, helpers `dsSelection`/`dsCount`/`dsRingFill`/`dsFillDelta`. One new test target (`ASCNDDesignSystemTests`). No call-site behaviour change. |
| 3 — core screens | Today / Workout / Rest / Fuel / Progress: raw `.spring`/`.smooth`/`.snappy`/`.timingCurve` literals replaced by token values through the existing `DSMotion.animation(_:reduceMotion:)` gate; raw `sensoryFeedback` replaced by `.dsHaptic(event)`. A few durations deliberately changed (see §4). |
| 4 — Koa + rewards | Bedroom/celebration/peek scenes onto tokens + semantic haptics. `KoaBedtimeActor` TimelineView now pauses when the app backgrounds (KOA-T11). `DSHaptics.peekFeedback(allDone:)` pure helper. No new scenes, no new entrances. |
| 5 — consistency sweep | 67 remaining animation sites + 6 haptic sites routed the same way; `SegmentPressStyle` folded into `DSPressStyle`; all 5 Settings toggles get `.dsHaptic(.toggle)`. |
| 6 — validation | `dsAnimation` View helper deleted (0 call sites); docs only. |

## 2. Why it cannot regress performance by construction

Each claim below was checked against the diff `60f5d690..HEAD`, not assumed:

1. **Same animations, different parameters.** Every rewired site animates the same view
   property it animated before (opacity, offset, scale, trim, numeric text) with a
   token `Animation` value instead of a hand-written one. No new animated property, no
   new animating view, no new `withAnimation` block was added. The render work per frame
   is unchanged; only the easing curve / duration differs.
2. **Delta-only fills.** Ring/bar fills that used to re-animate from 0 on every state
   change now use `dsFillDelta`: the first fill in a session animates, later fills
   animate only the delta. Fewer animated frames than before, never more.
3. **No per-frame allocations introduced.** The new code is static `Animation` values
   and a pure `DSHaptics.feedback(for:)` lookup (enum → struct, no allocation beyond
   the value itself). No closures captured per frame, no new `ObservableObject`, no new
   `@State` driving redraws. `DSMotionTokens` is a namespace of `Double` constants.
4. **TimelineView pauses — strictly less work.** The one TimelineView the mission
   touched (`KoaBedtimeActor`) gained a background pause (`paused: reduceMotion ||
   scenePhase != .active`); before the mission it ran 60 fps in the background until
   the scene clock expired. Every other Koa scene was reviewed and left alone (room hero
   30/60 fps with off-screen + Reduce Motion + background pause, bedroom breathing
   24 fps with its plan built outside TimelineView). No frame rate was raised anywhere.
5. **Render cache untouched.** No change to `KoaPaint.plan`, `StudioPlans`, or any
   caching — zero matches in the diff. The ~5.8 ms release / ~7.7 ms debug plan-build
   cost recorded in `CONSTRAINTS_AND_DEFERRED.md` (KOA-T49) is unaffected.
6. **No new dependencies.** `Package.swift` gained only a `.testTarget` for the
   already-existing `ASCNDDesignSystem` module. No SPM package, no new import.
7. **No new background work.** No `Task`, `Task.detached`, `DispatchQueue`,
   `Timer`, `Combine`, or `asyncAfter` added in Swift code (the matches in the diff
   are research-doc prose). No new network, disk, or HealthKit work.
8. **Haptics are cheaper or equal.** Raw `.success` (notification feedback) on
   intermediate states was replaced by lighter `.impact` events or removed; the
   `sensoryFeedback` trigger mechanism itself is unchanged. No haptic fires more often
   than before — several fire less often (e.g. Today coin burst now gated to appearance
   only; `KoaPeekHost` success no longer fires on dismiss).
9. **Reduce Motion is strictly cheaper.** Under Reduce Motion the gate returns `nil`
   (instant state change, no animation) at every rewired site — including sites that
   previously still animated (e.g. `DemoTempo` phase change animated 0.2s easeInOut
   under Reduce Motion before Phase 5).

## 3. CI evidence

Run on PR head `0d462ff9` (2026-11-30 06:43 UTC; `gh pr checks 1061`):

| Job | Status | Duration |
|---|---|---|
| core-linux | pass | 4m18s |
| swiftlint | pass | 1m22s |
| app-macos | **fail** — 4 Swift compile errors, all fixed in Phase 6 (`c689ac12`) | 16m54s |
| gate | **fail** — 1/343 steps (`native-motion-audit`), fixed in Phase 6 (`c689ac12`) | 16m21s |

The two failures, both introduced by the mission itself and both fixed in Phase 6
(CI must re-run after the coordinator pushes — Phase 6 does not push):

1. **app-macos:** `Button { tapTick += 1; onX() } { ... }` at `KoaRestScreen.swift`
   :213/:225/:332 and `WorkoutFocusViews.swift:256` — two unlabeled trailing
   closures, which Swift rejects ("consecutive statements on a line must be
   separated by ';'"). Fixed by adding `label:` to the second closure (the form
   `RestCard.swift` already used). This is the third SwiftUI-API-shape failure on
   this PR caught only by `app-macos` (after `SensoryFeedback.ImpactWeight` and
   the `sensoryFeedback(_:trigger:condition:)` gate form).
2. **gate:** `native-motion-audit` flagged `RecordCelebrationView.swift:98-99` —
   the two `withAnimation` calls sit 10 lines below `if reduceMotion`, outside the
   audit's 5-line window (Phase 4's comment pushed them down; at base they were 4
   lines below, inside the window). Fixed by routing both through
   `DSMotion.animation(..., reduceMotion:)` and dropping the now-redundant
   `if/else` (gate returns `nil` → instant assignment, identical behaviour).
   Verified locally: `native-motion-audit.mjs` now reports XANH (913 files).

What CI does and does not prove: `core-linux` runs the pure-logic tests
(`DSMotionTokensTests`, `DSHapticsTests`) on Linux; `app-macos` compiles the full
SwiftUI app on macOS (the only job that sees the `#if canImport(SwiftUI)` code —
both SwiftUI-API failures on this PR were caught there, not on Linux); `gate` runs
the repo checks (`native/tools/check.mjs`); `swiftlint` enforces style. **None of
these measures runtime performance.** A green CI means "compiles, tests pass, no
regression the checks can see" — not "feels the same".

## 4. Risks — deliberate feel changes that need a human eye

These are value changes, not accidents; each is recorded in `MOTION_SYSTEM.md`:

- **ActivityRings draw-on 1.4s → 0.8s** (`ringFill` + 0.3s delay, was
  `.timingCurve(0.16, 1, 0.3, 1, duration: 1.4).delay(0.3)`). Visibly faster — the
  single most noticeable change in the mission. Needs Kiệt's eye on simulator.
- **`.snappy` → `standard` spring-to-smooth** across Workout / WeightTrendCard /
  TemplateFormView (Phase 5). Springs feel different from smooth curves even at the
  same duration — "less bouncy" is a feel judgement, not a number.
- **Message-send spring 0.38s → 0.25s; scroll-to-bottom 0.45s → 0.25s; ShopView spot
  pan 0.45s → 0.25s; ProgressLine fill spring 0.5s → 0.25s; WeekBars grow spring
  0.6s → `entrance` 0.55s smooth.** All faster; all need the feel review.
- **Koa peek present 0.5s spring → `emphasis` 0.45s; Koa pop spring → `emphasis`
  (less bouncy than the old damping 0.55); record-celebration fade 0.22s →
  `standard`.** Celebration timing changes — check the peek/record-pop rhythm on
  simulator.
- **Reduce Motion behaviour changed at several sites** (now instant where it was a
  0.25s fade / 0.2s crossfade / 0.55s entrance). Correct per the mission's Reduce
  Motion policy (§6), but verify it reads as intentional, not broken, with Reduce
  Motion on.

## 5. NOT RUN — exact checklist for simulator / device

None of this ran anywhere. It must run before the mission is called done:

1. **Feel review, simulator, every duration change in §4** — walk Today, Workout,
   Rest, Fuel, Progress, Koa room/bedroom, Shop, TellKoa, Settings; light + dark.
2. **Haptics on a real device** — set-tick, workout finish, rest pause/resume,
   Settings toggles, Koa peek/celebration, onboarding steps. Simulator cannot verify
   haptics.
3. **120Hz / ProMotion feel** — the `.snappy` → `standard` changes and the faster
   fills were tuned on paper; check they don't feel rushed at 120Hz.
4. **Frame-time measurement via Instruments** — Time Profiler + Core Animation
   instrument on the Today scroll, Koa room idle loop, and celebration overlays;
   confirm no dropped frames vs. the pre-mission build. This is the only item that
   produces numbers; it has never been run for this mission.
5. **E2E settle times** — several screens now animate faster; if any E2E test waits
   on animation completion, re-check its timeouts (the `e2e` label decision is in the
   PR body: not attached — see §6).
6. **Reduce Motion on, simulator** — verify the newly-instant transitions read as
   intentional.
7. **AX3 / XXXL** — the mission touched no layout, but the press-style fold
   (`SegmentPressStyle` → `DSPressStyle`) should be eyeballed at large text sizes.

## 6. E2E label decision

**Do NOT attach the `e2e` label.** Per `AGENT_SESSION.md` §6b, `e2e` is only for big
layout/navigation changes. This PR adds no zoom pairs (Phase 3 added none), changes
no navigation structure, and rewires screens in place — animation values and haptic
events only, no layout, no new screens, no route changes. The E2E suite's existing
coverage is unaffected; item 5 in §5 is a precaution, not a reason to run the full
E2E gate. (The coordinator applies the label if it disagrees; this report records
the decision and the rationale.)
