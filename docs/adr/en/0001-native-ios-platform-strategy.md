# ADR-0001: Native iOS (SwiftUI); React Native kept for Android

*English translation of [`../0001-native-ios-platform-strategy.md`](../0001-native-ios-platform-strategy.md). The Vietnamese file is authoritative.*

- **Status:** Accepted (5 Oct 2026). Product authority: Kiệt. Owner: lane A.

> **Partly superseded (29 Nov 2026)** by [ADR-0004](0004-drop-rn-reference.md): React Native is
> no longer the behaviour reference (owner, 17 Nov, confirmed 28 Nov). Decision 2 (`native/` is the
> Android app) and the "golden vectors in both TS and Swift" part of decision 3 no longer apply.
> The text below is kept as history.

## Context

The owner tested the React Native app (`native/`, Expo 57 / RN 0.86) on a real iPhone many
times. Interaction bugs kept coming back: the Dynamic Island did not update on ±15 s taps
(#211–#213), the progress ring jumped in chunks, in-app and Live Activity state drifted apart,
toasts covered the tab bar (#210), and widget target signing broke (#204).

Two root causes: the Swift parts (widgets, Live Activity) went through a bridge and config
plugins, and there was no Xcode in the development loop — Swift had never been compiled in CI.

## Decision

1. **iOS = a new native SwiftUI app in `apps/ios/`**, the source of truth for the iOS
   experience, built in vertical slices starting with the workout flow.
2. **`native/` (React Native) keeps its name and location** and remains the Android app. The
   RN iOS build stays buildable until the native app passes GO/NO-GO.
3. **The backend (`supabase/`) is shared and owns the data.** iOS does not recompute numbers
   the server has computed. Client-side shared logic (scores, readiness, coin economy…) is
   locked with **golden vectors** (`spec/vectors/*.json`) run in both TS and Swift.
4. **No `apps/web`** until there is a real web feature (marketing / help / privacy / account).
5. **Legacy files at the repo root** (Vite, Capacitor, `ios/App`, root `package.json`) are not
   deleted until a dedicated cleanup PR has checked every reference.

## Technical choices for `apps/ios`

| Item | Choice | Why |
|---|---|---|
| Language | Swift 6, strict concurrency | Data races caught at compile time — Live Activity and timers are where they appear. |
| UI | SwiftUI + Observation (`@Observable`) | Native, little boilerplate; UIKit only where SwiftUI lacks something. |
| Project | **XcodeGen** (`project.yml`); `.xcodeproj` not committed | Four agents can edit in parallel without `.pbxproj` conflicts. |
| Modules | One local SPM package `ASCNDKit` with several targets | Clear module boundaries; Core builds and tests on Linux. |
| Minimum iOS | **18.0** | Zoom transitions, `@Entry`, new Observation / Swift Testing APIs. iOS 26 Liquid Glass behind `if #available` with fallbacks. |
| Backend client | `supabase-swift` | Official client; session in the Keychain. |
| Bundle id | Release `com.ascnd.fitnessos` (same as RN, to update over it); Debug `com.ascnd.fitnessos.dev` | Old and new builds side by side for comparison. |
| Team | `Z54JL44R9Z` | Not a secret. |
| Tests | Swift Testing; golden vectors read from `spec/vectors` | Run on macOS CI and Linux. |

## Consequences

- CI needs a macOS runner for `apps/ios` (free for a public repository).
- Building to an iPhone: `brew install xcodegen && cd apps/ios && xcodegen`, then open
  `ASCND.xcodeproj`. TestFlight distribution from CI is a separate task that needs App Store
  Connect secrets added by the owner.
- Risk: two client codebases must behave the same — mitigated by writing specs and golden
  vectors before code, moving derived data to the server, and old↔new forensics per slice.
