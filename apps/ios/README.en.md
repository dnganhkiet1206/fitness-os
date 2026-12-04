# ASCND iOS (native) — English

SwiftUI app, iOS 18+, Swift 6 strict concurrency. Decision record:
[ADR-0001](../../docs/adr/en/0001-native-ios-platform-strategy.md). Status and known limits:
[`docs/CONSTRAINTS_AND_DEFERRED.md`](docs/CONSTRAINTS_AND_DEFERRED.md) (Vietnamese, dated ledger)
and [`docs/HISTORY.en.md`](../../docs/HISTORY.en.md). Vietnamese original: [README.md](README.md).

## Run on an iPhone or simulator (Mac + Xcode 16 or later)

```sh
brew install xcodegen          # first time only
cd apps/ios
xcodegen                       # generates ASCND.xcodeproj from project.yml
open ASCND.xcodeproj
```

Pick the **ASCND** scheme and a device, then Run.

- The Debug build has bundle id `com.ascnd.fitnessos.dev` and display name **ASCND Dev**;
  Release is `com.ascnd.fitnessos`. Signing team `Z54JL44R9Z` (not a secret).
- Re-run `xcodegen` after any pull that changes `project.yml` or adds/removes files. The
  `.xcodeproj` is generated and never committed.
- Debug-only switches: launch argument `-uiTestFakeBackend` runs the app against an
  in-process fake Supabase with seeded data (used by the accessibility UI tests and simulator checks).
- Building without the Watch target (no watchOS SDK): see `docs/AGENT_SESSION.md` §6.

## Architecture

```
project.yml                   XcodeGen: targets, build settings, bundle ids
ASCND/                        the app target
  App/                        entry point, tab root, AppServices (dependency container)
  Features/<Area>/            screens per area: Today, Workout, Builder, Exercises,
                              Nutrition, Progress, Mascot (Koa), Assistant (AI coach),
                              Onboarding, Settings, Community, Reminders, Body, …
  Design/                     shared view pieces
  Resources/                  Assets, Localizable.xcstrings (en / vi / es)
ASCNDWatch/                   Apple Watch app (set logging, rest timer)
ASCNDWidgets/                 home / lock screen widgets, Live Activities
Packages/
  ASCNDKit/                   local SwiftPM package
    ASCNDCore                 pure domain logic — NO SwiftUI/UIKit; builds and tests on Linux
                              (workout day, plans, Koa economy, sync policy, search, …)
    ASCNDDesignSystem         tokens and components
    ASCNDLiveActivity         Live Activity attributes shared with the widget
    ASCNDTestSupport          golden vectors, fixed clocks (tests only)
  ASCNDStore/                 SQLite via GRDB 7: offline outbox, read cache, per-account state
  ASCNDBackend/               Supabase client: auth, PostgREST rows, Edge Function calls
```

Data flow, in one sentence: screens talk to controllers/books in `ASCNDCore`; writes that
must survive an app kill go to the **outbox** in `ASCNDStore` *before* the UI says "saved",
and a worker sends them to Supabase with retry/permanent-failure rules defined once in
`ASCNDCore/Sync` ([ADR-0003](../../docs/adr/en/0003-ios-sync-outbox.md)).

Rules that keep this structure healthy:

- `ASCNDCore` must not import UI frameworks; CI job `core-linux` enforces it.
- The server owns data. Row-level security is on every user table; identity always comes
  from the JWT, never from a request body.
- Every user-facing string lives in `Localizable.xcstrings` with keys like `area.name`, in
  en / vi / es. No hard-coded display text.

## Tests

```sh
cd apps/ios/Packages/ASCNDKit && swift test     # macOS or Linux (Swift 6.1+)
```

- App-level tests: `ASCNDTests` (unit/snapshot) and `ASCNDUITests` (accessibility audit).
  Maestro E2E was dropped on 3 Dec 2026; `ios-release-gate.yml` still checks that the UI test
  mode is absent from the Release binary.
- Backend: `supabase/tests/{all-migrations,core,community}/run.sh` (PostgreSQL 16) and the
  mutation runners `core/reverse.py`, `community/b_reverse.py`; `deno test supabase/functions/`.

## Adding a module

Add a `.target` in `Packages/ASCNDKit/Package.swift`, then add it to the app's
`dependencies` in `project.yml` if the app uses it.
