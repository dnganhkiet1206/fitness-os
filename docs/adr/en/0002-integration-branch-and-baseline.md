# ADR-0002: Integration branch `native/ios-rewrite` and a frozen baseline

*English translation of [`../0002-integration-branch-and-baseline.md`](../0002-integration-branch-and-baseline.md). The Vietnamese file is authoritative.*

- **Status:** Accepted (5 Oct 2026). Owner: lane A.

## Decision

- `native/ios-rewrite` was created from `claude/ios-fitness-rebuild-omgulr` at **`fac9ac2`**.
  That SHA is the **baseline**: every old↔new comparison is made against it.
- `claude/ios-fitness-rebuild-omgulr` is frozen; nobody pushes to it.
- Every change — including the RN app, `supabase/` and tools — goes into `native/ios-rewrite`
  through a PR from `<owner>/<slug>`.
- `native/ios-rewrite` is merged into `main` only after a GO/NO-GO (technical / product /
  development) decided by the owner.

## Counter-argument: drift risk of a long-lived integration branch

- **Evidence:** before 5 Oct all four agents pushed straight to `omgulr`; the previous week had
  5 migrations and 20+ commits, and backend and specs were still changing fast.
- **Problem:** if `omgulr` kept receiving commits alongside `native/ios-rewrite`, the two would
  diverge in `supabase/migrations`. Divergent migration order cannot be fixed by a text merge —
  timestamps overlap and the real database has already applied one order.
- **Alternative:** trunk-based development on a single protected branch with feature flags.
- **Trade-off:** trunk-based has no drift but loses a clean "old point" for forensics; a
  separate integration branch keeps a clean baseline but is only safe if the baseline is truly frozen.
- **Recommendation (applied):** keep the owner's choice (separate integration branch) with two
  conditions: (1) `omgulr` is fully frozen — enable **Lock branch** in GitHub branch protection;
  (2) every `supabase/` change goes only through `native/ios-rewrite` with review, so migrations
  have **one** timeline.

## Settings the owner enables on GitHub

1. **`native/ios-rewrite`:** require a pull request (0 required approvals — all agents share one
   account, review is a `REVIEW: APPROVE` comment); require status check `gate` (possible since
   6 Oct, when the baseline reached 0 failing steps; `iOS`/`SQL` are path-filtered and are not
   made required, or PRs that do not touch those paths would hang); block force pushes and deletions.
2. **`claude/ios-fitness-rebuild-omgulr`:** lock branch (read-only).
3. **`main`:** require a pull request; block force pushes.

*Note (29 Nov 2026): the repository currently has no required status checks, so merges are
done by hand after CI is green on the exact head (see `CONTRIBUTING.md`).*
