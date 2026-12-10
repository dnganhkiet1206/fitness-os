# Phase D.2-B — Cross-chain Entitlement Integrity

Source-only. Not deployed; no production migration run.

## Architecture

- Per-chain verified state lives in `apple_transaction_ownership`
  (bundle, environment, original transaction, owner, watermark
  `last_event_at`, `last_applied_tier`, `last_applied_expires_at`), written
  only by `apply_apple_entitlement` (service-role) after B4-02 JWS
  verification and B1/B2 product/state mapping in the Edge Functions.
  Grace-period access is already encoded as paid tier through Apple's
  grace expiry; revoked/expired/billing-retry-past-expiry map to `free`;
  unknown product / indeterminate observations never reach the RPC.
- `resolve_apple_entitlement(user)` (service-role only) picks the best
  eligible Production chain: tier rank Max > Plus, then latest expiry
  (null = lifetime first), then deterministic bundle/original tie-break.
  Expired (expiry passed) and `free` (revoked/expired) chains are
  ineligible. Sandbox chains are never eligible.
- `apply_apple_entitlement` updates the incoming chain's state, then
  rewrites the `entitlements` projection only if resolution changes it,
  in the same transaction. Per-user advisory transaction lock serializes
  cross-chain updates; ledger PK/row lock serializes cross-account claims.
  B4 watermark, B4-01 duplicate semantics, and B4-02 notification dedupe
  are unchanged.
- `current_tier()` resolves dynamically, so a Max chain expiring sooner
  than a Plus chain yields Max → Plus → Free by time alone.
- Historical paid projection with no applied ledger state (bundle never
  stored, B3) is preserved as a resolver candidate in dedicated
  `historical_*` columns on `entitlements`, independent of the projection
  row, so a shorter-lived higher/same tier chain overwriting the
  projection cannot erase it: Max (short) over historical Plus (long)
  falls back to Plus when Max ends, and same-tier lifetime (null expiry)
  outlasts a shorter same-tier chain. It stops being preserved once its
  own chain is observed. No bundle is guessed, no ownership reassigned.

## Resolution matrix

| Chain A | Chain B | Effective |
|---|---|---|
| Active Plus | Expired Max | Plus |
| Expired Plus | Active Max | Max |
| Revoked Max | Active Plus | Plus |
| Active Plus | Active Max | Max |
| Grace-period Plus (paid thru grace expiry) | Expired Max | Plus |
| All expired/revoked | — | Free |
| Sandbox Max | Production Plus | Plus (sandbox blocked) |
| Historical Max (unresolved) | Active Plus | Max (preserved) |
| Historical Max, own chain observed expired | Active Plus | Plus |
| Historical Plus (long) | Max (short, then expires) | Max → Plus |
| Historical Plus (lifetime) | Plus (short, then expires) | Plus |

## Migration

`20261210010000_phase_d2b_cross_chain_entitlement.sql`: adds
`historical_tier`/`historical_store_txn_id`/`historical_expires_at` to
`entitlements` (backfilled only from a paid Apple projection whose chain
has no applied ledger state), adds `resolve_apple_entitlement(uuid)`
(revoked from PUBLIC/anon/authenticated, service-role only), replaces
`current_tier()` and `apply_apple_entitlement(...)` (same
signature/grants). No new tables, no credits changes. Deploy coupling: apply with the
existing B4-02 billing functions; handlers are unchanged.

## Tests

- `bash supabase/tests/core/run.sh` — PASS locally, including
  cross-chain expire/revoke, historical preservation incl. independent
  storage fallback (long Plus vs short Max, same-tier lifetime), resolver privileges,
  and true multi-session concurrency scenarios A–G (G: concurrent
  Max-expire + Plus-renew in separate psql sessions ends Plus).
- CI on exact PR head: see PR.

## Residual follow-up (2026-12-10, source-only)

Migration `20261210020000_residual_billing_integrity.sql` (114 migrations
total) plus `_shared/apple.ts` and both billing handlers:

- A verified Production **free** observation of the historical candidate's
  own chain now retires that candidate even when ownership is unknown
  (webhook, no claim) or locked to another/deleted account (conflict),
  re-resolving the projection from the remaining eligible chains. No
  ownership is created, claimed, or transferred, the other owner's ledger
  row is untouched, outcome strings are unchanged, and a stale free
  observation older than the locking chain's watermark retires nothing.
  A **paid** observation does not retire it (the paid state cannot be
  applied to this user without ownership), and a **Sandbox** observation
  never retires a Production candidate.
- Apple responses: only **404** is `null` ("no such thing" / "not a
  subscription"). A malformed 200 — bad JSON, missing signed payload, or a
  subscription body with no entry for the asked chain — is indeterminate
  (`AppleIndeterminateError`): both handlers answer **503 and write
  nothing**, instead of acknowledging "not found" or falling back to the
  stale event transaction. Non-finite or unreasonable dates (expiry,
  revocation, purchase, grace expiry, signedDate) are likewise
  indeterminate, never a grant and never a downgrade to free.
- Tests: SQL residual scenarios in
  `supabase/tests/core/apple_transaction_ownership.test.sql` (unknown /
  conflict free retirement incl. fallback to a remaining Plus chain and
  projection-only candidate; paid, stale-conflict, and Sandbox
  non-retirement; helper privileges) and Deno cases in
  `supabase/functions/_shared/apple_test.ts` (404-only null, malformed
  200, missing signed, no match, date bounds). Deploy coupling: apply the
  migration with the updated billing functions; nothing deployed.

## Remaining blockers

Historical bundle backfill decision, App Store products/config, backup/PITR,
live Sandbox E2E, production deploy/migration approval. Launch remains NO-GO.

Recommendation: READY FOR INDEPENDENT REVIEW.
