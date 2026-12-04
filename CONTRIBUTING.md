# Contributing to ASCND

English summary of the working rules. The detailed Vietnamese originals are
[`AGENTS.md`](AGENTS.md) and [`apps/ios/docs/AGENT_SESSION.md`](apps/ios/docs/AGENT_SESSION.md);
if the two languages disagree, the Vietnamese file is the source and this page should be fixed.

## Before you change anything

1. `apps/ios/docs/CONSTRAINTS_AND_DEFERRED.md` — known limits, deferred work, what is deployed.
   Items under "deferred" are not built until their condition is met, even if easy.
2. `apps/ios/docs/PRODUCT_DECISION_V1.md` — product direction (summary in `docs/HISTORY.en.md` §1).
3. `docs/REPO_MAP.md` — which folders are live.

## Branches and pull requests

- Branch from `origin/native/ios-rewrite`, named `<owner>/<slug>` (e.g. `claude/exercise-search`).
- Open the PR **into `native/ios-rewrite`**. `main` is merged only by the product owner.
- Merge only when CI is green **on the exact head commit**, using a **merge commit** —
  never squash, never force-push, never rebase a shared branch. History is the audit trail.
- PR description: **Found / Changed / How checked / NOT RUN**. Anything not verified goes
  under NOT RUN — never imply it was checked.
- Any PR that touches a limitation or deferred item updates the ledger
  (`CONSTRAINTS_AND_DEFERRED.md`) in the same PR. Lines are never deleted: strike through,
  add the date and the evidence.
- Small changes are batched into one PR. Maestro E2E was dropped on 3 Dec 2026 (Kiệt's
  call); merge on green `gate`, `app-macos`, `core-linux` (plus `release-gate` when it runs).

## CI gates

| Job | What it checks |
|---|---|
| `app-macos`, `core-linux`, `swiftlint` | App build, Swift tests on macOS and Linux, lint |
| `gate` (Quality gate) | `native/tools/check.mjs` — legacy checks, string catalogue rules, SQL mutation coverage, many static rules |
| `sql`, `all-migrations`, `deno` | SQL suites, every migration applies cleanly, Edge Function tests |
| `validate` (Motion Kit) | 3D assets match the kit and pass QA thresholds |

## Production

No production deploys, migrations, or account creation without the owner's explicit approval
for that specific action. Record each one in the ledger with the date and the read-only checks
done afterwards. App data in development is test data: it may be modified, never permanently
deleted.

## Database

- New behaviour = a **new** migration; never edit an applied one.
- Do not redefine an older function/policy just to patch it — it hides the mutation tests of the
  original. Prefer triggers, `REVOKE`, or `SECURITY INVOKER` wrappers.
- Every rule gets a test that goes red when the rule is removed (`supabase/tests/*/reverse.py`,
  `b_reverse.py --coverage`).

## Code comments and language

The codebase grew with Vietnamese comments (≈72% of Swift comment lines on 29 Nov 2026).
Code identifiers are English. From 29 Nov 2026:

- **New or rewritten doc comments on core types** (`ASCNDCore`, `ASCNDStore`, `ASCNDBackend`,
  `supabase/functions`, migrations) are **English, or English first followed by Vietnamese**.
- Comments explain *why* (the decision, the measured bug, the trade-off), not *what* the code says.
- Do not mass-translate old comments in unrelated PRs — translate a comment when you touch it.
- User-facing text lives only in `Localizable.xcstrings` (en / vi / es).
- Commit messages and PR descriptions may be Vietnamese or English; English entry points
  (`README.md`, `docs/HISTORY.en.md`, `docs/adr/en/`) must stay current when their subject changes.
