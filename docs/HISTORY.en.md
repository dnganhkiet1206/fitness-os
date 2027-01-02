# ASCND — Engineering History (English summary)

*Written 29 Nov 2026 for readers who do not read Vietnamese (for example a prospective
acquirer or a new engineering team). Much of the day-to-day record — commit messages, PR
descriptions, the constraints ledger — is in Vietnamese: on 29 Nov 2026, 54% of commit
subjects and 75% of PR titles contained Vietnamese. This page is the map; the linked
sources are the detail.*

## 1. What ASCND is

ASCND is a native iOS training app built around **Koa**, a koala companion. The product
direction was fixed by the owner on 21 Oct 2026 (`apps/ios/docs/PRODUCT_DECISION_V1.md`,
"direction A"): an adaptive personal training system — keep a weekly schedule, adjust the
plan when life changes, and see real progress through Koa.

- **Invest deeply:** weekly plan, workout sessions, Daily Plan, Koa, *Gains* (the single
  visible progress scale), activity logging and real progress.
- **Keep small:** nutrition (fast meal logging, calories/protein, water), body metrics,
  quests, medals, analytics.
- **Deferred:** social feed, messaging, community challenges, AI features not yet verified
  end to end.
  *(2 Jan 2027: the social feed, messaging, challenges and moderation were removed from the app, code
  included; server tables are untouched. The own-profile page and the admin tools stayed.)*
- **Principles:** Koa never punishes rest (no rank loss for absence; scheduled rest days are
  not failures); one progress scale (Gains), coins are only in-game currency; XP removed
  from the UI.

**Status (29 Nov 2026):** not published on the App Store. There are **no real users**; all
data in the app is test data. The decision to delay launch is about investment, not
product readiness — see `apps/ios/docs/CONSTRAINTS_AND_DEFERRED.md` §0.

## 2. Codebase at a glance

| Area | Where | Notes |
|---|---|---|
| iOS app (SwiftUI, iOS 18+) | `apps/ios/ASCND` | ~955 Swift files, ~198k lines incl. tests |
| Core logic (pure Swift, runs on Linux CI) | `apps/ios/Packages/ASCNDKit` (`ASCNDCore`, `ASCNDDesignSystem`) | Domain rules, Koa economy, search, sync policy |
| Local storage | `apps/ios/Packages/ASCNDStore` | SQLite (GRDB), offline-first outbox |
| Backend client | `apps/ios/Packages/ASCNDBackend` | Supabase (auth, PostgREST, Edge Functions) |
| Watch app, widgets, Live Activities | `apps/ios/ASCNDWatch`, `apps/ios/ASCNDWidgets` | Set logging and rest timer on the watch |
| Database | `supabase/migrations` (120 files) | Row-level security on every user table |
| SQL tests | `supabase/tests` (43 suites) + mutation runners | Every migration rule has a "break it and the test goes red" case |
| Edge Functions (Deno) | `supabase/functions` (12) | AI coach and reviews (Gemini via `ASCND_AI_*`), food scan, body check, purchases, account deletion |
| 3D exercise guides | `docs/exercise-visual-system`, Motion Kit pipeline | Owned motion data (no CMU/Mixamo), rendered to USDZ |
| Legacy React Native app | `native/` | No longer the behaviour reference (owner, 17 & 28 Nov). Kept because its checker `native/tools/check.mjs` is still a CI gate |

Test volume: ~344 Swift test files, plus Deno tests for every Edge Function and the SQL
suites above.

## 3. Timeline

| Period | What happened |
|---|---|
| Feb–Mar 2026 | Web prototype (Vite/React), wrapped with Capacitor for iOS (PRs #1–#3, 10 Mar). |
| Aug 2026 | React Native app (`native/`) becomes the main client; product doc `PRODUCT.md`. |
| 5–7 Oct 2026 | **Native rewrite starts** on branch `native/ios-rewrite`. Four parallel agent lanes: **A** core and data (offline outbox on SQLite, session lifecycle, sync, Supabase writer), **C** design system and screens (tokens, components, workout screens), **D** verification (golden vectors from the RN app, RN-vs-native differential runner, account-isolation and idempotency tests), **B** integration. 110 PRs merged in three days. |
| 8–16 Oct | Feature parity phase (54 PRs) (#527 "Phase 2–9"): onboarding, reminders, manual workout logging, weekly plan, exercise guides, mascot room, readiness, awards, weekly challenges, nutrition, weight/sleep/body logs, widgets. |
| 17–21 Oct | Account deletion in app (App Store 5.1.1(v)), sign-in with Apple / Google / email, food and exercise library (USDA + 180 Vietnamese dishes), Koa wardrobe and widgets. **21 Oct: Product Decision V1.** |
| 22 Oct–4 Nov | Redesign around V1: Today carousel, Progress, Koa's room and scenes, quests, "Koa's Week", pause/break mode kept on the server, Face ID lock and data export, AI coach memory. Five internal audit rounds; E2E flows (Maestro). |
| 5–16 Nov | Koa animation and room scenes; Apple Watch app; one shared day strip and ink accent colour; **3D exercise guides** (bench press, squat, curl, shoulder press) and the Motion Kit; exercise library search with typo tolerance and duplicate detection. |
| 17–24 Nov | Hardening: CI for every migration and Deno test, client timeouts, Koa economy audit (KOA-T01…T60) with server-side claim gates, accessibility passes. |
| 28–29 Nov | **Master Audit** (security, data, CI, history reconciliation) and follow-up fixes: re-authentication before account deletion (SEC-06), privacy bounds on block lists and DMs (SEC-07/14), body-check photo ownership, AI token accounting; both migrations applied and `delete-account` v2 deployed to production on 29 Nov. Exercise search learns from the user's picks and corrects misspellings. Repository branches cleaned from 595 to 16 (see `docs/BRANCH_ARCHIVE.md`). |

## 4. How work was done

- **Branch flow:** every change is a branch → PR into `native/ios-rewrite` → CI green on the
  exact head → **merge commit** (never squash, never force-push). `main` is only touched by
  the owner. So `git log native/ios-rewrite` contains every commit with its PR number.
- **PR descriptions** follow *found / changed / how checked / NOT RUN* — what was not
  verified is always written down.
- **Coordination and reports:** GitHub issue **#527** (Vietnamese).
- **Decisions and limitations:** `apps/ios/docs/CONSTRAINTS_AND_DEFERRED.md` — a dated ledger;
  lines are never deleted, only struck through with date and evidence. This is the best
  single source for "what is known to be incomplete".
- **Production changes** (migrations, function deploys, account creation) only after the
  owner approves each one in chat; each is recorded in the ledger.
- **CI gates:** Swift tests (macOS + Linux), SwiftLint, all-migrations build, SQL suites and
  mutation coverage, Deno tests, Motion Kit validation, the legacy `check.mjs` gate.

## 5. Known gaps a buyer should know (29 Nov 2026)

From the ledger and the Master Audit (`docs/audits/`):

- Not launched; no real-user data; no staging Supabase project, and point-in-time recovery
  is **off** on production.
- Sign in with Apple token revocation needs four `APPLE_SIGNIN_*` secrets that are not yet
  set; until then revocation is logged, not performed.
- After a password-reset link sign-in, a password change is not forced (the deletion path
  is protected since 29 Nov).
- ~~Four E2E flows have been red since 18 Nov (Maestro not installed on the current machine).~~
  3 Dec 2026: Maestro E2E dropped entirely (Kiệt's call). `ios-e2e.yml` and `apps/ios/.maestro/`
  removed; the Release binary check moved to `ios-release-gate.yml`.
- AI features depend on a Gemini key; failed AI calls still count against quota (SEC-20,
  owner decision pending).
- History is bilingual; this page and `docs/BRANCH_ARCHIVE.md` are the English entry points.

## 6. Where to read further

| Question | Source |
|---|---|
| Why a feature exists / was cut | `apps/ios/docs/PRODUCT_DECISION_V1.md` |
| What is incomplete, deferred, or deployed | `apps/ios/docs/CONSTRAINTS_AND_DEFERRED.md` |
| How an agent/engineer is expected to work | `AGENTS.md`, `apps/ios/docs/AGENT_SESSION.md` |
| Security and backend audits | `docs/audits/` (rounds 1–3, live checks 28 Nov) |
| Work on deleted branches | `docs/BRANCH_ARCHIVE.md` (tags `archive/*`, PR refs) |
| 3D exercise pipeline | `docs/exercise-visual-system/` |
| Every change | `git log native/ios-rewrite` and the PR it names |
