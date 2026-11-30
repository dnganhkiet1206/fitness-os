# Motion Intelligence Research — ASCND (Phase 1, docs only)

- **Status:** DRAFT — Phase 1 research for the Motion Intelligence mission. No code changes, no dependency added.
- **Author:** Worker B (Phase 1 research)
- **Date / access date for all sources:** 2026-11-30 (all pages fetched or searched 2026-11-30 CST; crawl timestamps on the fetched pages read 2026-11-30 05:52–05:53 UTC).
- **Base:** `origin/native/ios-rewrite` @ `725cd1bf`. App: native iOS SwiftUI, min deployment iOS 18, Swift 6.
- **Scope:** motion/haptics/navigation-transition research only. Community is FROZEN (Kiệt 29/11) — out of scope. RN is DROPPED (ADR-0004) — never referenced.

## Claim labels

Every factual claim in this document carries one label:

- **VERIFIED** — read in a public official doc or public repo page fetched during this pass (URL cited).
- **OBSERVED** — seen in a public demo/listing (App Store listing, public video/demo page), not in code.
- **USER-REPORTED** — from public user reviews / third-party critique, not from the vendor.
- **UNVERIFIED** — could not be confirmed in this pass; must be checked before acting on it.

## 0. What already exists in ASCND (read first, extend — don't duplicate)

**VERIFIED** (repo, `apps/ios`, base `725cd1bf`):

- `Packages/ASCNDKit/Sources/ASCNDDesignSystem/DSMotion.swift` — the single motion gate today. It is minimal: `DSMotion.animation(_:reduceMotion:)` returns `nil` when Reduce Motion is on; `transitionDuration = 0.25`; `pressDuration = 0.1`; plus a `View.dsAnimation(_:value:reduceMotion:)` helper. There is **no token table, no haptic helper, no duration/easing catalogue** yet — that is the gap this mission fills.
- `ASCND/Features/Today/TodayGlass.swift` — the de-facto motion reference implementation:
  - `TodayEntrance`: first-entry fade + blur 6 + 14pt rise, `.smooth(duration: 0.55)` with 0.05s stagger per `order` (capped at 4), total ≤ 200ms per the comment; Reduce Motion → fade only; UI-test mode skips the slide (Maestro #801: a sliding card once intercepted taps).
  - `TodayPressStyle`: press scale 0.97, opacity 0.85, `.spring(duration: 0.28, bounce: 0.25)`; Reduce Motion → opacity only.
  - `ZoomSource` / `todayZoom`: `matchedTransitionSource` + `navigationTransition(.zoom(...))` (iOS 18) already in use.
  - `StatusBarScrim`: scrim fade `.easeOut(duration: 0.18)` gated through `DSMotion.animation`.
  - `RootSwipeGuard`: disables the interactive pop gesture while Today is the root (iOS 26 quirk: after a zoom open/close, the full-screen pop recogniser still fires at root). **Any navigation-transition work must not fight this guard.**
  - `PureBlur`: hides the tint subviews of `UIVisualEffectView` by matching the private class-name string `VisualEffectSubview` — this is view-hierarchy inspection of a public UIKit class, not a private API call, but it is fragile by construction; motion work must not extend this pattern.
- `apps/ios/docs/AGENT_SESSION.md` §5 (design language): warm-paper background on every screen (`.ascndPage()`), Apple-Music-style glass cards (`DSCard` / `todayCard` + `TodayPressStyle`), **ONE** ambient glow, Reduce Transparency → solid backgrounds, "motion: smooth and subtle (`.smooth`, `todayEntrance`, `todayZoom`), not showy". §6/§6b–6d: verification gates (fast gates, `swift test` in the three packages, simulator QA, snapshot tests via `swift-snapshot-testing` 1.19.7 pinned in `project.yml` **test-only**, a11y audit).
- Existing dependency precedent: `swift-snapshot-testing` is already pinned as a **test-only** SPM dependency — the repo already accepts a well-maintained, MIT, test-scoped dependency, but has **no runtime motion dependency** today.

## 1. Apple research — native APIs to prefer

All seven requested Apple pages were fetched successfully on 2026-11-30 (none failed).

### 1.1 HIG — Motion

Source: https://developer.apple.com/design/human-interface-guidelines/motion — **VERIFIED**.

- Add motion purposefully; never motion for its own sake. Gratuitous/excessive animation distracts and can cause physical discomfort.
- Make motion optional: never use motion as the **only** way to communicate important information; supplement with haptics/audio.
- Feedback motion must follow gestures and expectations (a view revealed by sliding down must not dismiss sideways).
- Aim for brevity and precision in feedback animations — brief, precise feedback conveys information better than prominent animation.
- In apps, generally avoid adding motion to UI interactions that occur frequently; the system already animates standard elements subtly.
- Let people cancel motion: don't make people wait for an animation to finish before acting, especially on repeat.
- Animated SF Symbols (SF Symbols 5+) where it makes sense.
- Games: 30–60 fps default; let people customise for performance/battery.
- System components already include motion and adapt to accessibility settings and input method (e.g. Liquid Glass responds more emphatically to direct touch than to a trackpad). Page last updated 2025-09-09 (Liquid Glass guidance added).

**ASCND read:** this is the mission's restraint doctrine in Apple's own words. It directly supports the token targets (100–500ms), the "no entrance animation on every return" rule, and "no haptics on every scroll".

### 1.2 SwiftUI — Animation

Source: https://developer.apple.com/documentation/swiftui/animation — **VERIFIED**.

- `Animation` describes the visual transition when a state value changes; `linear` = mechanical/constant speed, easing (e.g. `easeOut`) = natural.
- Apply with `.animation(_:value:)` (value-scoped — the correct pattern), `withAnimation(_:_:)` (whole state change), or `Binding.animation(_:)` (binding-scoped).
- Modifiers: `.delay(_:)`, `.repeatCount(_:autoreverses:)` / `.repeatForever(autoreverses:)`, `.speed(_:)`.
- `Animation.spring` (persistent spring, preserves velocity across successor springs) and `Animation.interpolatingSpring` (damped spring producing [0,1] values, additive across overlapping animations).
- `Animatable` conformance is what makes custom properties animatable (Shapes conform by default).

**ASCND read:** prefer value-scoped `.animation(_:value:)` / `withAnimation` with an explicit token; never the bare `.animation(_:)` without a value (deprecated pattern that animates everything — the "broad implicit animation" ban in the system doc).

### 1.3 SwiftUI — NavigationTransition

Source: https://developer.apple.com/documentation/swiftui/navigationtransition — **VERIFIED**.

- Three styles: `.automatic` (system picks per context), `.crossFade`, `.zoom(sourceID:in:)` (zooms the appearing view from a source view).
- Applied via `.navigationTransition(_:)` on the destination; source marked with `.matchedTransitionSource(id:in:)`.
- **Availability: iOS 18+** for `.zoom` / `matchedTransitionSource` — **VERIFIED** via Hacking with Swift ("New in iOS 18", https://www.hackingwithswift.com/quick-start/swiftui/how-to-create-zoom-animations-between-views) and The Swift Dev (https://www.theswift.dev/posts/swiftui-zoom-navigation-transition/ — "available starting in iOS 18, iPadOS 18, tvOS 18, watchOS 11, visionOS 2"). Since ASCND's min deployment is iOS 18, no availability gate is needed — but the API must still be used with stable model IDs, never array indices.

### 1.4 SwiftUI — SensoryFeedback

Source: https://developer.apple.com/documentation/swiftui/sensoryfeedback — **VERIFIED**.

- Feedback kinds: `.start` / `.stop` (activity started/stopped), `.alignment`, `.decrease` / `.increase` (value crossed a significant threshold), `.levelChange`, `.selection`, `.pathComplete`, `.success` / `.warning` / `.error`, `.impact(weight:intensity:)` / `.impact(flexibility:intensity:)`, plus `.press(...)` / `.release(...)` / `.selection(...)` feedback types for touch-down / touch-up / value-change.
- Played with `.sensoryFeedback(_:trigger:)`, `.sensoryFeedback(trigger:_:)` (closure form), and the conditional form `.sensoryFeedback(_:trigger:condition:)`.
- **Availability: iOS 17+** — **VERIFIED** via multiple secondary sources (https://course.zynfos.com/ios-development-swift/ios-animations; https://www.skillavatars.com/skills/ios-swiftui — feature matrix lists `sensoryFeedback` at 17). Above ASCND's iOS 18 floor, so usable unconditionally.

**ASCND read:** `sensoryFeedback` is the haptic API for the whole §7.1 event map. It is trigger-driven (declarative, no generator lifecycle to manage) and the system suppresses/adjusts it under accessibility settings. Core Haptics is reserved for the one case `sensoryFeedback` cannot express (a custom multi-event pattern — see §1.6).

### 1.5 SwiftUI — Animations (overview)

Source: https://developer.apple.com/documentation/swiftui/animations — **VERIFIED**.

- The three ways to animate (see §1.2) plus `Animatable`, `AnyTransition` built-ins (`.slide`, `.scale`, custom transitions), `GeometryEffect`, `Namespace`, `Transition`, `ContentTransition` (transitions *within* a single view, e.g. numeric text), `UnitCurve`, `AnimationContext`.
- Key types for ASCND: **`PhaseAnimator`** (cycles automatically through a collection of phases, each a discrete step) and **`KeyframeAnimator`** (per-property keyframe tracks running in parallel).
- **Availability: iOS 17+** for `PhaseAnimator` / `KeyframeAnimator`, spring presets (`.smooth` / `.bouncy` / `.snappy`), `.spring(duration:bounce:)`, `.symbolEffect`, `withAnimation(...completionCriteria:completion:)` — **VERIFIED** via https://charmotion.app/guides/add-animation-to-ios-app and the API-availability tables in the animation-patterns skill (https://github.com/ryuhowoo/claude-code-apple-skills/blob/HEAD/skills/design/animation-patterns/SKILL.md). All usable unconditionally at iOS 18.

**ASCND read:** `PhaseAnimator` = multi-step sequences (celebration beats, Koa attention loops, onboarding steps); `KeyframeAnimator` = precise per-property timelines (the "hop"/squash-and-stretch class). Both replace the fragile `DispatchQueue.main.asyncAfter` chaining pattern. `.contentTransition(.numericText())` is the right tool for counting numbers (XP, calories, streaks).

### 1.6 Core Haptics

Source: https://developer.apple.com/documentation/corehaptics/ — **VERIFIED** (page fetched; it is a short overview).

- Custom haptic + audio feedback from composable `CHHapticEvent`s: transient (switch-toggle-like) and continuous (ringtone-like) events, combined; parameters for intensity/sharpness, dynamic parameters that change a pattern during playback; custom audio as part of a pattern.
- **AHAP files**: JSON-like representation of synced haptics + audio, loadable from disk — the designable, reviewable, version-controlled format for custom patterns.
- System elements (pickers, switches, sliders) already provide haptics automatically; Core Haptics extends beyond the defaults.
- Availability: Core Haptics launched with iOS 13 — **UNVERIFIED** in this pass (the fetched overview page states no version); confirm against the SDK before citing. Irrelevant in practice: ASCND's floor is iOS 18.
- Hardware note: haptics do not play in the simulator (also stated by the Haptiq README, §2.6) — custom patterns need a real device to verify.

**ASCND read:** use Core Haptics **only** for at most one or two signature custom patterns (e.g. a distinct "workout completed" pattern) authored as AHAP files; everything else goes through `sensoryFeedback`. AHAP files are assets, reviewable in PRs — prefer them over hand-built `CHHapticPattern` code.

### 1.7 UIKit — fluid transitions

Source: https://developer.apple.com/documentation/uikit/enhancing-your-app-with-fluid-transitions — **VERIFIED**.

- iOS 18 introduces a fluid, **continuously interactive** zoom transition: the user can grab, drag, slow down, or reverse it mid-flight; app state and animation change seamlessly with the gesture.
- UIKit API: `UIViewController.preferredTransition = .zoom(options:sourceViewProvider:)`; the provider closure returns the thumbnail view, and receives a context so the correct thumbnail can be looked up if the detail page swipes between items.
- Available on iPhone and iPad (including iPad apps on visionOS); elsewhere the system falls back to default transitions.
- Interruption rules (important for ASCND's `RootSwipeGuard` context): interrupting a **pop** cancels it cleanly (disappearing → appearing within one runloop cycle); interrupting a **push** does NOT cancel the push — it completes to appeared, then a pop begins. New pushes/pops must not be gated on "is a transition running"; keep temporary transition state minimal; make lifecycle callbacks idempotent (they may be called multiple times); clean up in `viewDidAppear` / `viewDidDisappear` or `navigationController(_:willShow:animated:)` / `didShow`.

**ASCND read:** ASCND is SwiftUI-first, so the SwiftUI zoom API (§1.3) is the primary path. The UIKit page matters for two reasons: (1) it documents the interruption semantics the SwiftUI zoom transition inherits — never gate navigation on transition state; (2) if a SwiftUI zoom ever needs a UIKit escape hatch (e.g. a `UIViewControllerRepresentable` screen), `preferredTransition = .zoom` is the sanctioned equivalent. No private API is involved anywhere here.

### 1.8 Native API availability summary (iOS 18 floor)

| API | Min iOS | Status for ASCND |
|---|---|---|
| `withAnimation`, `.animation(_:value:)`, `Animation.linear/easeIn/easeOut/easeInOut`, `spring(response:dampingFraction:)` | 13–16 | **VERIFIED** — usable, legacy spring form |
| `sensoryFeedback`, `PhaseAnimator`, `KeyframeAnimator`, `.smooth`/`.bouncy`/`.snappy`, `.spring(duration:bounce:)`, `.symbolEffect`, `withAnimation(completionCriteria:completion:)`, `.contentTransition` | 17 | **VERIFIED** — usable unconditionally |
| `matchedTransitionSource`, `navigationTransition(.zoom)`, `preferredTransition = .zoom` (UIKit) | 18 | **VERIFIED** — usable unconditionally, no `#available` needed |
| `glassEffect`, `GlassEffectContainer`, Liquid Glass materials | 26 | **VERIFIED** (Apple iOS 26 feature page; already used in `TodayGlass.swift`) — guard with `#available(iOS 26, *)` / fallback material; already the established pattern in the codebase |
| Core Haptics (`CHHapticEngine`, AHAP) | 13 (UNVERIFIED version) | **VERIFIED** as an API — use only for custom AHAP patterns |
| `matchedGeometryEffect` | 14 | **VERIFIED** — available, but do NOT use across `NavigationStack` pushes; that is what the iOS 18 zoom API is for |

### 1.9 APIs deliberately NOT used

- **No private Apple APIs, no undocumented selectors, no method swizzling, no `_UIPortalView`** (mission constraint). Nothing in §§1.1–1.8 requires any of these. `matchedGeometryEffect` is public but misused for navigation — excluded for that purpose, not for in-screen morphs.
- `UIViewPropertyAnimator` / `CADisplayLink` / Core Animation directly: available as a UIKit escape hatch, but SwiftUI springs + `TimelineView` cover ASCND's needs; reaching for them needs a written reason in the PR.

## 2. Open-source evaluation

Method: each repo's public GitHub page fetched 2026-11-30 (repo metadata, README, license, releases/tags counts) plus Swift Package Index where it resolved a version question. Nothing was built, run, or screenshotted on this VM (no Xcode/Swift toolchain). Swift 6 compatibility is reported only where a source states it; otherwise **UNVERIFIED**.

### 2.1 Comparison table

| | MotionBook | Pow | swiftui-navigation-transitions | Lottie iOS | SwiftUI-Motion-Library | Haptiq | Rive iOS *(discovered)* |
|---|---|---|---|---|---|---|---|
| Repo | https://github.com/younatics/MotionBook | https://github.com/EmergeTools/Pow | https://github.com/davdroman/swiftui-navigation-transitions | https://github.com/airbnb/lottie-ios | https://github.com/BigTsung/SwiftUI-Motion-Library | https://github.com/thisIsTheFoxe/Haptiq | https://github.com/rive-app/rive-ios |
| What it is | **Catalog** of 103 iOS motion/transition/UI libraries (`catalog.json` + `llms.txt`); 59 run live in the MotionBook App Store app. **Not a runtime library.** | SwiftUI "change effects" (spray/jump/ping/rise/shake/shine/spin) + transitions (`movingParts.*`) + haptic/sound feedback | Custom push/pop transitions for `NavigationStack` via one modifier; built-ins `default`/`fade`/`slide`; custom-transition DSL; `.edgePan`/`.contentPan` interactivity | Renders After Effects (bodymovin JSON) vector animations natively; play/loop/scrub/speed/reverse; runtime colour/value overrides | 145 copy-paste SwiftUI motion effects in 9 categories (text, button, card, shape, background, number, particle/3D, transition, Metal shaders); SPM or copy single files; `llms.txt` + agent skill + MCP server | **Design-tool app** (not a library): record/design/visualise/export haptics; AHAP import/export; "Figma/Lottie for haptics" | Vector animation runtime with **interactive state machines** + data binding; `.riv` assets authored in the Rive editor; Metal renderer |
| License | MIT — **VERIFIED** | MIT — **VERIFIED** | MIT — **VERIFIED** | Apache-2.0 — **VERIFIED** | MIT — **VERIFIED** | MIT — **VERIFIED** | **UNVERIFIED** in this pass (docs say "open-source runtimes"; license file not read — verify before any adoption) |
| Stars / forks | 1,473 / 145 — **VERIFIED** | 4,434 / 203 — **VERIFIED** | 1,094 / 49 — **VERIFIED** | 26,957 / 3,841 — **VERIFIED** | 6 / 0 — **VERIFIED** | 5 / 1 — **VERIFIED** | Not fetched in this pass — **UNVERIFIED** (well-known large project; do not cite a number) |
| Maintenance | Catalog refreshed **2026-11-23** by weekly workflow; 32 entries marked inactive/archived — **VERIFIED** | Last release **1.0.6, 13 Apr 2026** (Xcode 26.4 compile fix); repo "Updated Apr 13, 2026"; ~7 months quiet — **VERIFIED** (SPI + GitHub org page). Low churn by design, not abandoned, but no 2026-H2 activity. | **Actively maintained**: 0.20.0 released 14 Nov 2026 (SPI); README install snippet already references 0.21.0; Swift 6.2/6.3 CI matrix — **VERIFIED** | Last push **2026-10**, tag **4.6.1** — **VERIFIED** (MotionBook catalog, refreshed 2026-11-23); 72 releases, 1,362 commits | Created **2026-11-03**; **v0.6.0, 2026-11-04**; 29 commits; single author — **VERIFIED**. 27 days old at research time. | Created 2025-07-18; 26 commits; **0 releases/tags** — **VERIFIED**. Small side project. | **Actively maintained**: 6.28.0 + 6.28.1 + 6.29.0 shipped Oct–Nov 2026; legacy API deprecated in 6.29.0 — **VERIFIED** (release notes + Rive community update 2026-11-03) |
| Latest stable | n/a (catalog; no releases/tags) | **1.0.6** (13 Apr 2026) | **0.21.0** per README install snippet (GitHub, 30 Nov 2026); 0.20.0 confirmed on SPI (14 Nov 2026). 0.x = API not yet stable. | **4.6.1** | **0.6.0** (4 Nov 2026). 0.x = API not yet stable. | n/a (no releases) | **6.29.0** (Nov 2026) |
| Swift 6 compat | n/a | **UNVERIFIED** — no Swift 6 statement found in README/SPI in this pass; 1.0.6 fixed Xcode 26.4 compilation, which is weak evidence it builds on a current toolchain, not evidence of Swift 6 language mode. | **VERIFIED** — bumped to Swift 6.0 (#152), 6.1 (#170), 6.2 (#174); CI matrix Swift 6.2 + 6.3 (0.19.0 notes). | **UNVERIFIED** in this pass — README defers to Swift Package Index Swift-versions badge, which was not read. Must verify before adoption. | **VERIFIED** — README: "v0.6: Swift 6 ready (copied effects compile in Swift 6 apps)". | **UNVERIFIED** (app, not a dependency; irrelevant). | **VERIFIED** in substance — new Concurrency API; 6.29.0: `Worker`, `File`, `Artboard`, `StateMachine`, `ViewModelInstance` are `Sendable` (no warnings under complete concurrency checking). |
| iOS 18 support | n/a | iOS 15+ (README) — **VERIFIED**; runs on 18 by floor, no iOS 18-specific feature. | iOS 16+; 0.20.0 requires iOS 16, NavigationStack only — **VERIFIED**. | **UNVERIFIED** exact floor in this pass (README does not state it on the fetched page; SPI platform badge not read). Lottie 4.x supports modern iOS; verify floor before adoption. | iOS 17+; a few effects iOS 18+ (marked + `@available`) — **VERIFIED**. | n/a (tool app; requires real device for haptics). | iOS 14+ (Package.swift, via Rive docs) — **VERIFIED**. |
| SPM | n/a (catalog is data, not code) | Yes — **VERIFIED** (`.package(url:…, from: "1.0.0")`) | Yes — **VERIFIED** | Yes — **VERIFIED**, with a caveat: README recommends the **`lottie-spm`** repo (precompiled XCFramework, <500 KB repo pointer, ~8 MB binary) over the main repo (300+ MB with full git history). | Yes — **VERIFIED** (`from: "0.6.0"`; products `MotionLibrary`, optional `MotionShaders`, `MotionGallery`). | No (Xcode project app, not a package) | Yes — **VERIFIED** (Rive docs recommend SPM; `from: "6.24.0"` for the new runtime). |
| Transitive / binary deps | None | None declared in README — **UNVERIFIED** against `Package.swift` (not read). | None declared in README — **UNVERIFIED** against `Package.swift` (not read). Note: implementation bridges to UIKit (`UIViewControllerTransitioningDelegate` per its topic tags) — that is system-framework interop, not a third-party dep. | **Binary dep by design** via `lottie-spm`: precompiled XCFramework (~8 MB), code-signed since 4.4.0 (fingerprint published in README) — **VERIFIED**. No transitive source deps. | Zero dependencies — **VERIFIED** (README). `MotionShaders` needs Xcode 26 Metal toolchain download (on demand, Settings → Components). | n/a | Native C++ core + Metal renderer inside the package; **UNVERIFIED** whether any transitive SPM deps exist (Package.swift not read). |
| Privacy / security | n/a | No data collection surface (pure view effects) — inference, **UNVERIFIED** (no privacy statement found). | No data collection surface — inference, **UNVERIFIED** (no privacy statement found). | **VERIFIED** — "Lottie does not collect any data"; ships a privacy manifest for App Privacy Details; XCFrameworks code-signed (self-signed "Lottie iOS", fingerprint in README). | No data collection surface — inference, **UNVERIFIED** (no privacy statement found). | n/a (local tool; AHAP files are local). | **UNVERIFIED** (privacy manifest / data collection not checked in this pass). |
| Perf / memory overhead | n/a | Not documented in README — **UNVERIFIED**. Particle effects (`spray`/`rise`) allocate per-particle views; cost scales with particle count. | Not documented — **UNVERIFIED**. It replaces the system transition animator with a UIKit-backed one; per-transition cost, not ambient. | JSON assets are "extremely small in size but can be large in complexity" (README) — **VERIFIED** as a claim. Runtime renders vectors on the main thread; heavy/complex files can drop frames — **UNVERIFIED** for ASCND's assets (no assets exist yet). | README warns: looping effects "redraw every frame while on screen… avoid putting dozens of them in a list at once; pass `speed: 0` to freeze" — **VERIFIED**. | n/a | Rive's own Nov 2026 notes claim idle state-machine advance down 59% and faster list rows — **USER-REPORTED** by the vendor (benchmarks on vendor test files, M-series Mac). Treat as marketing until measured in ASCND. |
| Accessibility | n/a | **No Reduce Motion handling documented** in the fetched README — **UNVERIFIED** (effects are opt-in per call site, so ASCND could gate them, but the library does not gate itself). | README example shows `reduceMotion ? .fade(.in).animation(.linear) : .slide(.vertical)` — the library **supports** caller-side Reduce Motion branching — **VERIFIED**. | **No automatic Reduce Motion handling**: Lottie plays whatever the JSON says. ASCND must gate playback (don't autoplay; render a static frame) when Reduce Motion is on — **VERIFIED** as a design requirement (absence of a11y handling in the fetched README + HIG §1.1). Lottie views are not VoiceOver-meaningful by default; must be `accessibilityHidden` + labelled equivalent. | **VERIFIED** — README: "Reduce Motion support for anything that loops or moves a lot" (per effect). | n/a | **UNVERIFIED** in this pass (no a11y statement found in the fetched docs). `.riv` content is a visual canvas; same gating/labeling duty as Lottie applies. |
| API stability | n/a (data schema versioned in `schema/`) | 1.x stable; 0.x→1.0 migration guide exists (breaking) — **VERIFIED**. | **0.x — unstable by SemVer**; 0.20.0 removed `NavigationView` support and requires NavigationStack; `customNavigationTransition` renamed from `navigationTransition` (deprecated forwarding name kept) — **VERIFIED**. Expect breaking changes. | 4.x stable, mature API — **VERIFIED** (72 releases). | **0.x — unstable**; v0.6 renamed API (`speed` now always a multiplier) — **VERIFIED**. | n/a | 6.x; **breaking change in progress**: legacy API deprecated in 6.29.0, new Swift Concurrency API is the future; migration guide exists — **VERIFIED**. |
| Native SwiftUI achieves the same? | n/a | **Yes, almost entirely.** `shake` = `KeyframeAnimator`; `jump`/`spin`/`shine`/`ping` = `PhaseAnimator` + `symbolEffect` + springs; `spray`/`rise` particles = `TimelineView` + `Canvas` (more code, but ~30 lines); haptic change effects = `.sensoryFeedback`. Pow saves hand-tuning time; it adds no capability. | **Yes for ASCND's needs.** iOS 18 `.navigationTransition(.zoom)` + `.automatic`/`.crossFade` (already used in `TodayGlass.swift`) covers zoom/crossfade; system push covers the rest. What the library uniquely adds: custom push/pop transitions (slide/fade variants, custom DSL) + full-screen content-pan pop on iOS <26. ASCND does not need a custom push transition today. | **Partially.** Simple vector loops/celebrations: yes — `PhaseAnimator`/`KeyframeAnimator` + `Canvas` reproduce them, and the Koa Canvas renderer already draws the mascot. What native cannot do: play a **designer-authored After Effects file** without an engineer re-implementing it frame by frame. Lottie's value is designer throughput, not capability. | **Yes, by construction.** Every effect is pure SwiftUI the repo invites you to copy; the library is a gallery, not an engine. | n/a — it is a **tool**, not a runtime. Its output (AHAP) is consumed by native Core Haptics. | **No — for one specific case.** Interactive, state-driven character animation (Koa reacting to taps/state with blending between poses) is what Rive's state machine does and what SwiftUI animators do not do natively. For everything else (one-shot celebrations, loops), native suffices. |

### 2.2 Also noted (from the MotionBook catalog only — not separately evaluated)

- **ConfettiSwiftUI** (simibac/ConfettiSwiftUI): MIT, ★ 2.5K, tag `3.0.0`, last push 2026-01, SPM, SwiftUI — **VERIFIED** via MotionBook only. A one-trick celebration library; native `Canvas` + `TimelineView` confetti is a known ~50-line pattern, so it was not separately evaluated. If a celebration moment ever needs confetti and the native implementation proves fiddly, re-evaluate it then — do not adopt pre-emptively.

### 2.3 Dependency decisions

**ADOPT NOW: none.** The foundation phase is native-only. Every effect ASCND needs in Phase 1 is expressible with the iOS 17/18 APIs in §1, and the existing `DSMotion` + `TodayGlass` patterns already prove it in this codebase.

| Library | Verdict | One-line reason |
|---|---|---|
| MotionBook | **REJECT as dependency; ADOPT as reference** | It is a catalog, not code — keep the URL as a discovery index for future evaluations; nothing to install. |
| Pow | **REJECT** | Delight effects native SwiftUI already covers (`PhaseAnimator`/`KeyframeAnimator`/`sensoryFeedback`); ~7 months quiet, Swift 6 status unverified, no Reduce Motion gating documented, and its particle/showy effects cut against the mission's restraint rule. |
| swiftui-navigation-transitions | **REJECT** | iOS 18 native zoom/crossfade + system push already cover ASCND's navigation; the library adds a UIKit-bridged animator, 0.x breaking-change risk, and interplay risk with the existing `RootSwipeGuard`. Revisit only if a custom push transition is ever actually designed. |
| Lottie iOS | **DEFERRED — conditional adopt** | Adopt **only** if/when a designer authors After Effects celebration assets (achievement moments) that would otherwise need frame-by-frame re-implementation. See justification in §2.4. Until then, rejected for Phase 1. |
| SwiftUI-Motion-Library | **REJECT as dependency; ADOPT as copy-paste reference** | 27 days old, 6 stars, single author, 0.6.0 — far too immature to depend on; but MIT-licensed, zero-dep, per-effect files with Reduce Motion support, so individual effects may be **copied with attribution** (and adapted to ASCND tokens) instead of adding the package. Never copy without checking the file's license header. |
| Haptiq | **REJECT as dependency; ADOPT as workflow reference** | Not a library — a haptic design tool app. Use it (or its AHAP-first idea) as inspiration for how custom patterns are authored and previewed; its output format (AHAP) is native Core Haptics. |
| Rive iOS | **DEFERRED — conditional adopt, Koa-only** | The only candidate that does something native cannot: interactive state-machine character animation. Adopt **only** if Koa outgrows the Canvas renderer (state-driven poses/reactions); that is a product decision for Kiệt, not a Phase 1 engineering call. Verify license + privacy manifest first. |
| ConfettiSwiftUI | **REJECT (pre-emptive)** | One-trick library for a moment native `Canvas` confetti covers; not separately evaluated; revisit only on a demonstrated need. |

### 2.4 Lottie justification — why deferred, not adopted, and what would change the decision

The task requires justifying Lottie against native `PhaseAnimator`/`KeyframeAnimator` + the existing Koa Canvas renderer, including bundle size and accessibility.

**Against native, for ASCND's actual needs:**

1. **Koa must stay native Canvas.** Koa is a code-drawn 2D character (jointed SVG reference, Canvas renderer, 6 poses / 5 gestures / walk cycle / 34 expressions / 17 emotions sharing one silhouette — per the mascot-system research). A Lottie Koa would mean re-authoring the character in After Effects, forking the single source of truth, and losing the programmatic pose/expression control the mascot system was built for. Lottie is **not** a Koa technology.
2. **Celebration moments are small.** An achievement burst (rings closing, trophy, confetti) is a 300–500ms multi-phase sequence — exactly `PhaseAnimator`'s job, plus `.symbolEffect(.bounce)` on an SF Symbol and `.sensoryFeedback(.success)`. Native cost: tens of lines, zero binary size, automatic Reduce Motion gating through `DSMotion`.
3. **Bundle size.** Via the recommended `lottie-spm` route, Lottie adds a precompiled XCFramework of **~8 MB** (README, **VERIFIED**) plus the JSON assets. ASCND is a fitness app where download size matters for a first install; 8 MB for zero current use cases is unjustifiable in Phase 1.
4. **Accessibility is manual.** Lottie does not respect Reduce Motion or VoiceOver on its own. Every Lottie view would need a wrapper: gate autoplay on `accessibilityReduceMotion`, render a static first frame as the fallback, mark the view `accessibilityHidden(true)`, and provide a labelled text equivalent. That wrapper is more code than the native celebration it would replace.
5. **Designer throughput is the only real argument — and it doesn't apply yet.** Lottie's genuine value is that a motion designer can ship After Effects files without engineering re-implementation. ASCND has no motion designer producing `.json` assets today, and no achievement animation has been designed. Adopting the runtime before the assets exist is a solution without a problem.

**What would flip the decision:** a commissioned, Kiệt-approved set of After Effects celebration assets (e.g. 2–4 achievement animations) that a designer will iterate on independently of engineering. At that point, adopt `lottie-spm` 4.6.1 (pin exact), wrap it in a `DSMotion`-gated `LottieCelebrationView` (Reduce Motion → static frame; VoiceOver → hidden + text equivalent), budget the ~8 MB, and verify Swift 6 + iOS floor + privacy manifest in the adoption PR. Until then: **do not adopt**.

**Rive, same test:** Rive would flip only if Koa needs interactive state-machine behaviour (tap Koa → Koa reacts with blended pose changes driven by app state). That is a character-design decision, not a motion-system decision, and it also needs a `.riv` authoring workflow (Rive editor) that does not exist today. The new Concurrency API (6.24.0+, `Sendable` types in 6.29.0) is the only API to use if it ever happens; the legacy API is deprecated.

## 3. Competitor interaction analysis (public sources only)

Sources: official sites, App Store listings, help centres, public docs/demos, reviews, announcements. No auth bypass, no paywall bypass, no proprietary code. Claims are labelled per the scheme in §0. "OBSERVED" here means observed in a public listing/demo page, not in the running app — this VM cannot run any competitor app.

### 3.1 Apple Fitness (Activity rings + Fitness+)

Sources: https://support.apple.com/en-au/guide/watch/apd3bf6d85a6/watchos (Apple Support, **VERIFIED**); https://www.apple.com/qa/watch/close-your-rings/ (Apple, **VERIFIED**); https://www.androidauthority.com/apple-rings-finally-cares-about-my-real-world-schedule-3485084/ (**USER-REPORTED**/press); https://wolfnhare.com/activity-rings-by-design-why-gamified-health-metrics-stay-intuitive (design analysis, **USER-REPORTED**).

Learn from:
1. **Three numbers, one glance.** Move / Exercise / Stand compress all activity into three rings; everything else (steps, distance, flights) is secondary. ASCND's Today already leans this way — keep the "one glance answers today" rule for every card.
2. **Progress is continuously visible, not a daily verdict.** Every step fills the ring slightly — a micro-feedback loop (the analysis calls it "progress visibility"). ASCND should animate ring/gauge fills live as data lands, not just on screen entry.
3. **Completion is a small, earned celebration.** Closing a ring triggers a brief sparkler-like animation (press, **USER-REPORTED**); Fitness+ shows a ring-close animation on-screen during workouts (AppleInsider, **USER-REPORTED**). Short, tied to the achievement, then gone — the model for ASCND's achievement moments.
4. **Coaching is a sentence, not a dashboard.** "Walk an extra quarter of a mile a day" (Apple Support, **VERIFIED**). ASCND's readiness/coach copy should resolve to one actionable line.
5. **Streaks with a humane escape hatch.** watchOS 11 added Pause Rings and per-day goal changes (Android Authority, **USER-REPORTED**). ASCND's streak UI should offer pause/rest-day handling rather than a brutal reset — a product decision, but the motion implication is: never animate a streak loss punitively.

Do NOT copy:
- The rings' exact visual identity (colours, ring geometry, "Close Your Rings" language) — that is Apple's identity, and ASCND has its own warm-paper/glass language. Extract the principle (glanceable progress + earned micro-celebration), not the look.
- Loss-aversion pressure as a mechanic: the streak-reset dread that makes rings compulsive. ASCND is a coach, not a slot machine.

### 3.2 Apple Health (redesigned Health app)

Sources: https://www.apple.com/shop/browse/overlay/watch/health_app (Apple, **VERIFIED** — "Redesigned Health app… Insights tab… Health Age… Longevity tab… Coming late 2026"); https://9to5mac.com/2026/01/11/apple-health-new-features-and-overhaul-coming-ios-26-4/ (**USER-REPORTED**/press); https://www.itechguides.com/apple-launching-revamped-health-app-later-this-year-the-four-upgrades-originally-reported/ (**USER-REPORTED** — notes the four-upgrade bundle is **not confirmed** and Project Mulberry was reportedly scaled back Feb 2026).

Learn from:
1. **Insights tab, not a data dump.** Apple's stated direction is "clear insights… that adapt as your metrics evolve" (Apple, **VERIFIED**). ASCND's Progress/Insights should lead with the conclusion, with charts as evidence underneath — same progressive disclosure as WHOOP (§3.5).
2. **One number that explains itself.** Health Age "shows you exactly which factors are adding years and which ones are taking them off" (Apple, **VERIFIED**). ASCND's Readiness score needs the same: the number plus its top 2–3 contributors, visible without tapping.
3. **Logging must be two taps.** The reported redesign goal is "simplified metric logging… as easy as opening the app and tapping a couple of buttons" (9to5Mac, **USER-REPORTED**). Every ASCND log action (water, meal, weight) should be judged against the two-tap bar, with press feedback confirming the tap instantly.
4. **Proactive, not reactive.** The reported AI coach direction is "detects trends and suggests improvements before the situation gets worse" (Softonic summary of reporting, **USER-REPORTED**). ASCND's coach moments should arrive as timely nudges, not as a screen the user must go find.

Do NOT copy:
- Health's clinical, neutral visual system — ASCND's warm paper + Koa character is the differentiator; do not drift toward a medical-record aesthetic.
- Do not build ASCND's roadmap on the rumoured Health+ / AI-agent bundle: the reporting itself says it is unconfirmed and possibly scaled back. Compete on what Health ships, not on what it might ship.

### 3.3 Apple Music (Liquid Glass / Now Playing)

Sources: https://www.apple.com/os/pdf/All_New_Features_iOS_26_Sept_2025.pdf (Apple, **VERIFIED**); https://www.macstories.net/stories/ios-and-ipados-26-the-macstories-review/6/ (MacStories iOS 26 review, **USER-REPORTED**/press); https://appleinsider.com/articles/25/06/11/apple-music-ios-26-update-brings-motion-color-depth-to-the-iphone-lock-screen/amp/ (**USER-REPORTED**/press).

Learn from:
1. **Material morphs, it doesn't swap.** Liquid Glass toolbars "fluidly morph as you need access to more tools" (Apple, **VERIFIED**); "toolbar items don't open menus when clicked; they *morph* into menus" (MacStories, **USER-REPORTED**). ASCND's glass cards/sheets should morph between states (e.g. mini-player → full player pattern for the rest timer / workout bar) rather than crossfading between unrelated layouts.
2. **Chrome gets out of the way.** Dynamic tab bars "shrink to create more space as you scroll, and fluidly expand the moment you need them" (Apple, **VERIFIED**). ASCND's tab bar / bottom bars should follow the same scroll-aware shrink/expand — content first, chrome on demand.
3. **Motion follows the content, not the app.** Animated album art on the Lock Screen "interacts beautifully with the glass of the playback controls" and "the screen adapts to the music you're playing, not just the app" (Apple / AppleInsider, **VERIFIED**/**USER-REPORTED**). ASCND's ambient glow already follows this rule (one glow, content-driven) — keep it content-driven, never decorative.
4. **Controls come alive on touch.** "Buttons, sliders, switches… come alive with Liquid Glass as you interact with them" (Apple, **VERIFIED**). Press states must be immediate and physical (scale 0.97 + haptic), not delayed until the action completes.

Do NOT copy:
- The Liquid Glass look itself beyond what ASCND already uses: ASCND's glass is the system `glassEffect` (iOS 26) with its own warm-paper context — do not chase Music's full-bleed artwork treatment or its Lock Screen artwork mode. ASCND is not a media app; artwork-scale motion would be decoration.
- Do not animate album-art-style full-screen takeovers for fitness content; a workout summary is not a song.

### 3.4 Grok (mobile app)

Sources: App Store listings https://apps.apple.com/us/app/grok/id6670324846 (Apple, **VERIFIED** — listing text, v1.4.70, requires iOS 17.4+, 213.8 MB) and https://www.techspot.com/downloads/7797-grok-ai.html (**USER-REPORTED**/press summary).

Learn from:
1. **Streaming is the feedback.** Grok's core interaction is fast, well-reasoned replies arriving progressively (App Store, **VERIFIED**). The principle for ASCND's AI coach: never show a spinner and then a wall of text — stream, type, or stage the answer so the user sees progress within ~200ms.
2. **Voice is a mode, not a button.** Voice Mode is a full conversational state with personalities and live camera (App Store/TechSpot, **VERIFIED**). If ASCND ever adds voice coaching, it must be a dedicated mode with its own clear state and exit — not a mic button bolted onto a chat.
3. **State changes must be instant and obvious.** Grok's responsiveness (fast replies, immediate mode switches) is the "Grok" half of the mission's "Apple × Grok" direction: state changes feel fluid because they start immediately, even if they finish later.
4. **Animated characters set expectations they must meet.** Companions (Ani blushes, sends hearts as the bond grows — TechSpot, **USER-REPORTED**) show that a character's micro-reactions are the product. Koa's reactions must be equally deliberate — every Koa expression should map to a real app state, never random.

Do NOT copy:
- Grok's failure modes, which its own App Store reviews document (**USER-REPORTED**): voice lag ("say one to four words and pause five or more seconds"), lost state when leaving/returning ("opens onto imagine, have restart chat"), typing latency ("wait seconds for it to type a letter"). These are motion/state-management bugs, and ASCND's bar is: never lose the user's place, never stall input.
- The dark, maximalist, everything-at-once home (chat + Imagine + companions + voice). ASCND's restraint rule is the opposite: one thing per screen, one glow.
- Grok's visual identity, tone, and companion-character designs — extract responsiveness principles only.

### 3.5 WHOOP

Sources: https://www.925studios.co/blog/whoop-design-breakdown (**USER-REPORTED**/design analysis); https://www.dezzayn.com/apps/whoop (**USER-REPORTED**); https://ixd.prattsi.org/2026/09/design-critique-whoop-ios-app/ (**USER-REPORTED**/critique).

Learn from:
1. **Progressive disclosure in three tiers.** Glanceable scores → trend views → deep biometric graphs; "one glanceable dial on top, with tap-to-expand breakdowns underneath" (dezzayn, **USER-REPORTED**). This is the single most transferable pattern for ASCND's Readiness/Progress screens.
2. **One score, colour-coded, instantly evaluable.** Recovery 0–100 in a green/yellow/red ring "closes the Gulf of Evaluation… you open the app, you see the colour, and you know your state" (Pratt critique, **USER-REPORTED**). ASCND's Readiness should be equally instant — number + colour + one-line meaning, with the ring fill animated on entry (once, not on every return).
3. **Coaching prescribes, it doesn't just report.** Strain Coach gives a target exertion *range for the day* drawn as a goal band you fill (dezzayn, **USER-REPORTED**). ASCND's workout/rest guidance should likewise render as a fillable band, not a paragraph.
4. **The loop is the retention.** "The Strain-Recovery feedback loop creates a daily reason to open the app, driving retention without gamification gimmicks" (925studios, **USER-REPORTED**). ASCND's daily loop (readiness → plan → log → recovery) should be visible as a loop, with each step's completion feeding the next day's state.
5. **Every metric gets a plain-language takeaway.** Each card is "a number, its trend, and a one-line interpretation" (dezzayn, **USER-REPORTED**). No bare numbers in ASCND.

Do NOT copy:
- WHOOP's dark-only, data-dense canvas — ASCND is warm paper, light-first; do not import the near-black aesthetic or the graph density.
- Hidden gestures with no signifier: the critique's central complaint is the double-tap-the-band battery check ("an affordance without a signifier is functionally useless") and undiscoverable menus (Pratt, **USER-REPORTED**). Every ASCND gesture must have a visible affordance.
- The 30-item nightly journal as an interaction model — high-friction logging is the opposite of ASCND's two-tap bar.

### 3.6 Oura

Sources: https://ouraring.com/blog/new-oura-app-experience/ (Oura official blog, **VERIFIED**); https://www.digitaltrends.com/phones/i-used-the-brand-new-oura-ring-app-here-is-why-you-will-want-it/ (**USER-REPORTED**/hands-on); https://freedom251.com/oura-ring-app-gets-lovely-refresh/ (**USER-REPORTED**).

Learn from:
1. **Three tabs, not five.** The redesign condensed Home/Readiness/Sleep/Activity/Resilience into Today / Vitals / My Health (Oura, **VERIFIED**). The lesson: when an app gets dense, the fix is fewer top-level destinations, not a better-organised pile. ASCND should audit tab count before adding any new top-level section.
2. **Today is a "Top Stories" page.** "We wanted to make the Today tab like the 'Top Stories' page of a news app, delivering the most timely, relevant health updates" (Oura PM, quoted on the official blog, **VERIFIED**). ASCND's Today should be ordered by timeliness/relevance, not by feature.
3. **Scores as glanceable circles, always on top.** Readiness/Sleep/Activity as circles on the main screen (Digital Trends, **USER-REPORTED**). ASCND's Today hero should keep the same "scores first, detail on scroll" order.
4. **Vitals: baseline-relative, not absolute.** The Vitals tab shows each metric against the user's baseline and healthy range, with drop-downs for detail (Digital Trends, **USER-REPORTED**). ASCND's trends should always answer "compared to *my* normal", not just show a number.
5. **Calm over dense.** The refresh aims for health data that feels "clearer, calmer, and easier to act on" with "more breathing room" (freedom251 summary, **USER-REPORTED**). Restraint is a feature — it matches ASCND's "clean, minimal" direction.

Do NOT copy:
- Oura's subscription-gated emptiness: "if you don't pay… you'll see practically nothing" (CNN Underscored, **USER-REPORTED**). ASCND must never render a hollow shell where content should be; a locked feature gets no entry point (per AGENT_SESSION §4.3, "don't show a button that does nothing").
- The ring-form-factor excuse for thin interaction — Oura's app is the whole product for a screenless device; ASCND is a phone-first app and should use the phone's full interaction vocabulary (sheets, zoom, drag) rather than Oura's card-stack minimalism.

### 3.7 Strava

Sources: https://ixd.prattsi.org/2025/09/design-critique-strava-ios-app-2/ (**USER-REPORTED**/critique); https://github.com/princehabib17/rondo-app/blob/HEAD/docs/strava-design-reference.md (**USER-REPORTED**/third-party design reference — note: this is a stranger's design-token doc, not Strava's own; its motion numbers, 120ms fast / 220ms base with `cubic-bezier(0.2, 0, 0.1, 1)`, are **USER-REPORTED**, not Strava-published, but they corroborate the mission's token targets from an independent direction); https://www.educative.io/blog/strava-system-design (**USER-REPORTED**/systems analysis).

Learn from:
1. **One huge, unmissable primary action.** The circular Record/Start button is "large, clearly visible" with "immediate visual feedback like a timer starting/stopping, and the screen changing color/interface" (Pratt critique, **USER-REPORTED**). ASCND's "Start workout" deserves the same treatment: the biggest touch target on Today, with instant state change on tap.
2. **Kudos: instant, visible, single-gesture affirmation.** Tapping thumbs-up "directly and clearly results in the icon filling in, and the like count going up — a direct visual change" (Pratt, **USER-REPORTED**). The ASCND equivalent (any favourite/complete/check action) must fill + count in the same frame as the tap — never wait for the server round-trip. (Note: Community is FROZEN, so this applies to solo actions like logging/favouriting, not to social features.)
3. **Numbers earn their weight.** "Stat grids use large, bold, tightly-tracked numerals with small muted labels beneath, so a glance reads the headline metric" (rondo reference, **USER-REPORTED**); tabular figures keep splits aligned. ASCND's workout summaries and Progress stats should use the same hierarchy, with `.contentTransition(.numericText())` for counting changes.
4. **Maps make the achievement real.** "A route map is proof and trophy at once" (rondo reference, **USER-REPORTED**). Where ASCND has a spatial artefact (workout route, streak calendar), lead the summary with it — the artefact, not a badge, is the reward.
5. **Show the basics now, fill in the analytics later.** "Users may see their activity appear almost immediately with basic information, while more advanced analytics… are filled in moments later. This eventual consistency is an intentional trade-off" (Educative, **USER-REPORTED**). ASCND's post-workout summary should render instantly with headline stats and stream in the deeper analysis — never block the summary on the slowest computation.
6. **Fast tokens, corroborated.** The third-party reference's 120ms fast / 220ms base durations sit inside ASCND's starting targets (press 100–140ms, standard 220–320ms) — independent corroboration that the targets are in the right band (**USER-REPORTED**, not a Strava publication).

Do NOT copy:
- Strava Orange / the athletic, high-energy brand system — ASCND's identity is warm paper + signal colour only where it means something.
- The social feed as the home screen, kudos counts as identity, segment leaderboards as motivation. Community is frozen, and ASCND's motivation model is coaching, not competition.
- Unexplained jargon as interaction: the critique notes "Kudos" itself is never explained to new users, increasing the "gulf of evaluation" (Pratt, **USER-REPORTED**). Every ASCND term (readiness, strain, XP) needs a one-line plain-language explanation where it first appears.

## 4. Architecture recommendations (for the foundation phase)

1. **Extend `DSMotion`, don't replace it.** The gate function `DSMotion.animation(_:reduceMotion:)` is the right choke point and is already used across ~20 files. The foundation phase adds to it: a token table (durations + springs, see `MOTION_SYSTEM.md`), a haptic map (`DSHaptics`, trigger-driven via `.sensoryFeedback`), and view helpers. No second motion system, no parallel token source. `TodayGlass.swift` patterns (`TodayPressStyle`, `todayEntrance`, `todayZoom`) migrate onto the tokens; their behaviour stays identical unless a token deliberately changes it.
2. **Tokens live in one place, values flow one way.** `DSMotion` owns durations/springs; views read them. No magic numbers at call sites (the existing `0.55` entrance, `0.28` press spring, `0.18` scrim fade become named tokens or documented exceptions).
3. **Value-scoped animation only.** `.animation(token, value:)` / `withAnimation(token) { … }`. Never bare `.animation(_:)` without a value; never animate a whole screen because one number changed. This is both a correctness rule (unscoped animation is the top cause of "the whole screen slides") and a performance rule.
4. **Interruptible by construction.** Prefer springs (`.smooth`, `.spring(duration:bounce:)`) over fixed-curve timed animations for anything gesture-adjacent — springs preserve velocity when retargeted, timed curves don't. Never gate navigation or input on "is an animation running" (Apple UIKit fluid-transition guidance, §1.7). Any animation must be cancellable by the next user action.
5. **Navigation: system first.** Default push; `.crossFade` for same-level swaps; `.zoom` only where a real source view exists (card → detail, thumbnail → viewer) with stable model IDs. Custom push transitions are out of scope until a design requires one — and then native `Transition`/`NavigationTransition` comes before any library (§2.1).
6. **Sheets/modals: standard presentation + token.** `.sheet` / `.fullScreenCover` with the system transition; only the *content* inside animates on the tokens. No custom sheet animator in Phase 1.
7. **Haptics: one map, trigger-driven.** All haptics go through `.sensoryFeedback` with triggers from a single `DSHaptics` map (see `MOTION_SYSTEM.md` §3). No `UIImpactFeedbackGenerator` / `UINotificationFeedbackGenerator` calls scattered in views; no haptics on scroll or on every state change. Custom AHAP patterns (max 1–2, e.g. workout-completed) are assets in the bundle, loaded via Core Haptics, and need real-device verification.
8. **Koa stays on the Canvas renderer.** No Lottie/Rive Koa. Koa's motion work is `PhaseAnimator`/`KeyframeAnimator`/`TimelineView` driving the existing Canvas poses, gated by Reduce Motion, with expressions mapped to app state (Grok lesson, §3.4).
9. **Numbers animate with `.contentTransition(.numericText())`.** XP, calories, streaks, weights — counting changes are content transitions, not view transitions.
10. **No new runtime dependencies in the foundation phase.** See §2.3. If a later phase proposes one, it must pass the test in §2.3's "what would flip the decision" and arrive as a plan to Kiệt first (plan-first rule, 2026-11-17).

## 5. Performance considerations

- **Budget: 60 fps on the main thread, always; 120 Hz ProMotion is a bonus, not a requirement.** HIG Motion (§1.1): 30–60 fps default for games; for ASCND's UI, a dropped frame on a press is a defect, a dropped frame on a celebration is a blemish. Rank accordingly.
- **Prefer transform/opacity-only animation.** `scaleEffect`, `offset`, `opacity`, `blur` (small radii) are compositor-friendly. Avoid animating layout-affecting properties (frame sizes, padding) on every frame — they force re-layout. The existing `TodayEntrance` (opacity + blur + 14pt offset) is already in this class; keep it.
- **Blur is the expensive one.** `TodayEntrance` uses blur radius 6 and the status-bar scrim uses a live `UIVisualEffectView`. Both are fine once, but never put a live blur on a scrolling list or animate a blur radius continuously. Prefer crossfading between two pre-rendered states.
- **Looping effects must stop.** Any `TimelineView`/looping animator must stop redrawing when off-screen or finished (the SwiftUI-Motion-Library README's own warning, §2.1, applies to native loops too). Koa idle loops: pause when the view disappears; freeze with `speed: 0`-equivalent (stop the timeline) when the app backgrounds.
- **Particle/celebration effects: cap counts, one at a time.** Never run two particle systems simultaneously; never put a looping particle effect inside a `List` row.
- **Images/asset weight.** Any future Lottie JSON assets must be size-budgeted per file (the JSON is small, the rendered complexity is not — §2.1). No asset ships without a frame-time check on the oldest supported device class in the simulator + a real-device check by Kiệt.
- **Measure, don't assert.** This VM cannot build or profile. The foundation phase must include a measurement step on a real device (Kiệt's): press-to-feedback latency, ring-fill frame rate, and a 60s scroll test on Today with Instruments (Core Animation FPS + Time Profiler). Until measured, every perf claim in this doc is **UNVERIFIED**.
- **Reduce Motion is also a performance feature.** When Reduce Motion is on, animations collapse to opacity fades — which are also the cheapest animations. The accessibility path is the fast path; never "optimise" by skipping it.

## 6. Accessibility requirements

- **Reduce Motion (`accessibilityReduceMotion`) is a hard gate, not a preference.** Every animation in the app goes through `DSMotion.animation` (or an equivalent check). Reduce Motion means: no sliding, no scaling, no rotation, no blur-in, no zoom transitions (the system already degrades zoom to fade — **VERIFIED**, `TodayGlass.swift` comment + Apple docs), no looping motion, no particles. Opacity fades only. This is HIG §1.1 ("make motion optional") and existing ASCND practice.
- **Reduce Transparency (`accessibilityReduceTransparency`)**: glass → solid backgrounds (already the pattern in `TodayGlass.swift` / `DSCard`). Motion work must not introduce a new translucent surface without its solid fallback.
- **VoiceOver:** motion must never be the only signal. Every animated state change has a text equivalent (label/value change, announcement where the change is otherwise invisible). Animated/decorative views (Koa, celebrations, ambient glow) are `accessibilityHidden(true)` unless they carry meaning — and if they carry meaning, the meaning is also in text. Animated SF Symbols get no special VoiceOver treatment by default; verify labels on symbols that change meaning.
- **Dynamic Type:** motion must survive XXXL text. Scale/offset animations must not clip or overlap at large sizes; entrance animations must not move tappable targets while the user is trying to tap them (the Maestro #801 lesson in `TodayEntrance` — targets must be settled before they are hittable).
- **Differentiate Without Colour / colour-independent meaning:** readiness/ring states must not rely on colour alone (colour + number + label). Animation must not be the only differentiator either.
- **Haptics are a supplement, never the sole channel.** Per HIG §1.1, pair every haptic with a visual change. Users with haptics off (or on devices without a Taptic Engine) must lose nothing.
- **Motion sensitivity beyond Reduce Motion:** no sustained oscillation (HIG visionOS guidance warns specifically about ~0.2 Hz oscillation; the principle transfers — no pulsing/breathing loops on primary UI), no autoplay of large moving areas, no parallax that moves content under the user's finger.
- **Verification:** the existing a11y audit (`KoaAccessibilityAuditTests`, `performAccessibilityAudit()`, AGENT_SESSION §6d) is the gate. Every motion phase adds its screens to the audit; a new motion pattern ships only if the audit is clean on that screen (contrast, hit targets, VoiceOver labels, Dynamic Type, truncation).

## 7. Known risks

1. **iOS 26/27 churn.** Liquid Glass behaviour, `glassEffect`, and the zoom transition's pop-gesture quirk (`RootSwipeGuard` exists because of one) are all young APIs. Apple may change them in iOS 27.x. Mitigation: keep all glass/motion behind `DSMotion` + `DSCard` helpers so a system change is a one-file fix; never depend on glass internals.
2. **`PureBlur` fragility.** `TodayGlass.swift` hides tint subviews by private class-name matching. It works today, but an iOS update can rename those classes and silently re-tint the scrim. Motion work must not copy this technique elsewhere; if the scrim breaks, fix it in that one file.
3. **Zoom + `RootSwipeGuard` interplay.** Any new zoom source/destination pair must be tested against the root-pop-guard behaviour (swipe-back at root after a zoom close). New zoom adoption without that test is a regression risk.
4. **Third-party 0.x risk.** The two most interesting libraries (swiftui-navigation-transitions 0.21.0, SwiftUI-Motion-Library 0.6.0) are pre-1.0. Even the "rejected for now" verdicts must be re-checked before any later adoption — 0.x APIs break without warning.
5. **Lottie/Rive asset pipeline risk.** If either is ever adopted, ASCND gains an asset pipeline (After Effects or Rive editor) with no owner today. The cost is not the dependency — it is the authoring workflow, review process, and asset versioning. Do not adopt without naming the asset owner.
6. **Perf claims are unmeasured.** Nothing in this doc was run on a device or simulator (no Xcode on this VM). All durations are targets from the mission brief + corroborating third-party numbers, not measurements. The foundation phase must measure press latency and frame rate on a real device before tuning tokens.
7. **Health redesign (iOS 27.3) may reset the competitive bar.** Apple's redesigned Health app (Insights + Longevity/Health Age) is due publicly in December 2026 (memory, 2026-11-05/11-28). ASCND's readiness presentation must be re-compared against the shipped Health app once it lands — this research's Health section is based on Apple's preview page + reporting, not the shipped app.
8. **Grok is a moving target.** Grok's app changes weekly (App Store versions 1.4.58 → 1.4.70 within the fetched listings). Its interaction patterns should be re-checked when ASCND's AI-coach motion is designed, not taken from this snapshot.

## 8. Sources

Access date for all sources: **2026-11-30**. Fetched pages carry crawl timestamps 2026-11-30 05:52–05:53 UTC.

**Apple (official docs):**

- HIG Motion — https://developer.apple.com/design/human-interface-guidelines/motion
- SwiftUI Animation — https://developer.apple.com/documentation/swiftui/animation
- SwiftUI NavigationTransition — https://developer.apple.com/documentation/swiftui/navigationtransition
- SwiftUI SensoryFeedback — https://developer.apple.com/documentation/swiftui/sensoryfeedback
- SwiftUI Animations — https://developer.apple.com/documentation/swiftui/animations
- Core Haptics — https://developer.apple.com/documentation/corehaptics/
- UIKit fluid transitions — https://developer.apple.com/documentation/uikit/enhancing-your-app-with-fluid-transitions
- iOS 26 new features (Liquid Glass, Apple Music) — https://www.apple.com/os/pdf/All_New_Features_iOS_26_Sept_2025.pdf
- Apple Support: Track daily activity with Apple Watch — https://support.apple.com/en-au/guide/watch/apd3bf6d85a6/watchos
- Apple: Close Your Rings — https://www.apple.com/qa/watch/close-your-rings/
- Apple: Redesigned Health app — https://www.apple.com/shop/browse/overlay/watch/health_app

**Availability corroboration (secondary):**

- Hacking with Swift: zoom animations (iOS 18) — https://www.hackingwithswift.com/quick-start/swiftui/how-to-create-zoom-animations-between-views
- The Swift Dev: iOS 18 zoom navigation transitions — https://www.theswift.dev/posts/swiftui-zoom-navigation-transition/
- Charmotion: add animation to an iOS app (iOS 17 APIs) — https://charmotion.app/guides/add-animation-to-ios-app
- Animation patterns skill (API availability table) — https://github.com/ryuhowoo/claude-code-apple-skills/blob/HEAD/skills/design/animation-patterns/SKILL.md

**Open source:**

- MotionBook — https://github.com/younatics/MotionBook
- Pow — https://github.com/EmergeTools/Pow ; Swift Package Index — https://swiftpackageindex.com/EmergeTools/Pow
- swiftui-navigation-transitions — https://github.com/davdroman/swiftui-navigation-transitions ; Swift Package Index — https://swiftpackageindex.com/davdroman/swiftui-navigation-transitions
- Lottie iOS — https://github.com/airbnb/lottie-ios
- SwiftUI-Motion-Library — https://github.com/BigTsung/SwiftUI-Motion-Library
- Haptiq — https://github.com/thisIsTheFoxe/Haptiq
- Rive iOS — https://github.com/rive-app/rive-ios ; Rive Apple runtime docs — https://rive.app/docs/runtimes/apple/apple ; Rive runtime updates Nov 2026 — https://community.rive.app/c/announcements/rive-runtime-updates-november-3-2026 ; Rive 6.28.0 release — https://github.com/rive-app/rive-ios/releases/tag/6.28.0 ; Rive data binding guide — https://charmotion.app/guides/rive-data-binding-swiftui

**Competitors (public sources):**

- Apple Fitness/Health/Music: see Apple list above + https://www.androidauthority.com/apple-rings-finally-cares-about-my-real-world-schedule-3485084/ ; https://wolfnhare.com/activity-rings-by-design-why-gamified-health-metrics-stay-intuitive ; https://www.macstories.net/stories/ios-and-ipados-26-the-macstories-review/6/ ; https://appleinsider.com/articles/25/06/11/apple-music-ios-26-update-brings-motion-color-depth-to-the-iphone-lock-screen/amp/ ; https://9to5mac.com/2026/01/11/apple-health-new-features-and-overhaul-coming-ios-26-4/ ; https://www.itechguides.com/apple-launching-revamped-health-app-later-this-year-the-four-upgrades-originally-reported/
- Grok: App Store — https://apps.apple.com/us/app/grok/id6670324846 ; https://www.techspot.com/downloads/7797-grok-ai.html
- WHOOP: https://www.925studios.co/blog/whoop-design-breakdown ; https://www.dezzayn.com/apps/whoop ; https://ixd.prattsi.org/2026/09/design-critique-whoop-ios-app/
- Oura: https://ouraring.com/blog/new-oura-app-experience/ ; https://www.digitaltrends.com/phones/i-used-the-brand-new-oura-ring-app-here-is-why-you-will-want-it/ ; https://freedom251.com/oura-ring-app-gets-lovely-refresh/
- Strava: https://ixd.prattsi.org/2025/09/design-critique-strava-ios-app-2/ ; https://github.com/princehabib17/rondo-app/blob/HEAD/docs/strava-design-reference.md ; https://www.educative.io/blog/strava-system-design

**Repo (local, base `725cd1bf`):**

- `apps/ios/Packages/ASCNDKit/Sources/ASCNDDesignSystem/DSMotion.swift`
- `apps/ios/ASCND/Features/Today/TodayGlass.swift`
- `apps/ios/docs/AGENT_SESSION.md` (§5, §6–§6d)
- `apps/ios/project.yml` (swift-snapshot-testing 1.19.7, test-only)

---

*End of Phase 1 research. No code changed, nothing pushed. Companion document: `apps/ios/docs/design/MOTION_SYSTEM.md`.*
