# Phase D.2-A — AI credits reservation and accounting

Status: source-only. Not deployed, production migration not run, no App Store
Connect change, and not merged by this change.

## A. Architecture

- Accounting unit is one internal token credit, matching the existing
  `ai_credits.tokens_remaining` balance and provider `usage.total_tokens`.
- `tokens_remaining` is available balance; new `tokens_reserved` is balance
  held for in-flight or uncertain overage operations.
- `ai_credit_reservations` stores one operation per `(user_id,
  idempotency_key)`, its kind, gate, reserved/settled/charged tokens, status,
  expiry, provider reference, error code, and anomaly flag.
- `ai_credit_ledger` is append-only for the API role and records at most one
  `reserved`, `settled`, `released`, and `uncertain` event per reservation.
- Only overage operations hold credits. Maximum authorized charge is bounded
  server-side: `ai-coach` 32,768 tokens, `ai-log-parse` 4,096, and other
  overage kinds 16,384. Usage above the reservation is recorded as an anomaly
  and is never charged beyond the reserved amount.
- Settlement refunds the unused part of the hold. Known provider failure
  releases the full hold and decrements the counted call. Missing usage,
  handler failure after reservation, settlement failure, and expiry become
  `uncertain`: the hold is kept until trusted evidence settles or releases it.
  Recovery never guesses and never auto-refunds uncertain work.

## B. Migration

Migration `20261210000000_phase_d2a_credits_reservation.sql`:

- preserves legacy balances and fabricates no historical ledger entries;
- adds `tokens_reserved`, reservation/ledger tables, indexes, RLS/FORCE RLS;
- allows authenticated users to SELECT only their own reservation/ledger rows;
- creates service-role-only `reserve_ai_operation`,
  `settle_ai_operation`, `release_ai_operation`, and
  `reconcile_expired_ai_reservations` RPCs;
- revokes client EXECUTE from `ai_gate`, `claim_ai_call`, and
  `spend_ai_tokens`; `spend_ai_tokens` remains only as a fail-closed stub;
- must be applied together with all eight AI Edge Functions and
  `_shared/guard.ts`. Old functions fail closed after the migration, and new
  functions fail closed before it.

## C. Integration matrix

| Operation | Reservation | Settlement / release |
| --- | --- | --- |
| `ai-coach` | Atomic quota + overage hold before provider | Stream usage settles; missing usage uncertain; definitive rejection known-failed; unreachable/timeout/408/5xx uncertain |
| `ai-coach-memory` | Same | Payload usage settles; definitive rejection known-failed; unreachable/timeout/408/5xx uncertain; pre-dispatch handler failure known-failed; post-dispatch uncertain; fallback success after an uncertain attempt stays uncertain (full hold, anomaly) |
| `ai-log-parse` | Same, 4,096 cap | Payload usage settles; definitive rejection known-failed; unreachable/timeout/408/5xx uncertain; pre-dispatch handler failure known-failed; post-dispatch uncertain; fallback success after an uncertain attempt stays uncertain (full hold, anomaly) |
| `ai-meal-suggest` | Same | Payload usage settles; definitive rejection known-failed; unreachable/timeout/408/5xx uncertain; pre-dispatch handler failure known-failed; post-dispatch uncertain; fallback success after an uncertain attempt stays uncertain (full hold, anomaly) |
| `ai-smart-nudges` | Same | Payload usage settles; definitive rejection known-failed; unreachable/timeout/408/5xx uncertain; pre-dispatch handler failure known-failed; post-dispatch uncertain; fallback success after an uncertain attempt stays uncertain (full hold, anomaly) |
| `ai-weekly-review` | Paid-only gate preserved | Payload usage settles; definitive rejection known-failed; unreachable/timeout/408/5xx uncertain; pre-dispatch handler failure known-failed; post-dispatch uncertain; fallback success after an uncertain attempt stays uncertain (full hold, anomaly) |
| `body-check` | Tier/weekly/daily gate preserved | Payload usage settles; definitive rejection known-failed; unreachable/timeout/408/5xx uncertain; pre-dispatch handler failure known-failed; post-dispatch uncertain; fallback success after an uncertain attempt stays uncertain (full hold, anomaly) |
| `scan-food` | Tier/weekly/daily gate preserved | Payload usage settles; definitive rejection known-failed; unreachable/timeout/408/5xx uncertain; pre-dispatch handler failure known-failed; post-dispatch uncertain; fallback success after an uncertain attempt stays uncertain (full hold, anomaly) |

The iOS Edge caller and coach stream send a fresh `Idempotency-Key` UUID per
logical invocation. Duplicate/conflict keys return HTTP 409
`duplicate_operation` and do not call the provider again. If no valid key is
supplied, the Edge guard refuses the operation (fail closed) rather than
inventing a key that would make every retry a new charge. The key is not
bound to a payload fingerprint; a same-key replay returns duplicate/conflict
without dispatching the provider again.

## D. Security

- Edge validates the user JWT first; accounting RPCs are service-role only and
  receive the verified user id from server code, never from the request body.
- Reserve serializes each account with a transaction advisory lock and row
  locks, so entitlement, quota, idempotency, and balance are decided in one
  transaction.
- Clients cannot reserve, settle, release, debit, or choose an amount.
  Authenticated access to reservation/ledger tables is SELECT-own only.
- Settlement/release bind both reservation id and user id. Duplicate
  settlement is idempotent; duplicate reservation never reaches the provider.
- RPC/configuration failure in the Edge guard is fail-closed (`denied`).
- No pricing, credit issuance, top-up, refund policy, billing, `longTrends`,
  or `full3DLibrary` behavior is introduced here.

## E. Test report

Local evidence before PR CI:

- `bash supabase/tests/core/run.sh` — PASS, including reservation SQL, owner
  RLS, entitlement enforcement, RPC authority, audit bounds, and real
  multi-session concurrency (50 sessions contending for one coach overage
  reservation, same-key concurrency, duplicate settlement concurrency).
- `deno test supabase/functions/` — 111 passed, 0 failed (including 5 provider-failure classification tests: undispatched/definitive rejection releases, unreachable/timeout/408/5xx stays uncertain).
- Native gates PASS: `ai-boundary`, `edge-auth`, `ai-coach`,
  `coach-memory`, `ai-provider`, `scan-food-boundary`, `backend-doc`,
  `rpc-signatures`, `type-columns`, `dead-schema`, `edge-db`.
- `deno check` PASS for six handlers. `ai-coach-memory` and
  `ai-meal-suggest` retain pre-existing type errors on untouched lines
  (`plan(onFile, { add, ... })` and unknown `v` in `haveTargets`), also present
  at base `5cc80f45`.
- NOT RUN locally: production migration/deploy, live provider, App Store
  Connect, Sandbox, simulator/device, VoiceOver, Dynamic Type, haptics.

## F. Limitations

- Credits issuance/top-up/refund policy is still undecided and unimplemented.
- Uncertain reservations need an operational reconcile schedule, monitoring,
  and a support/admin resolution path; the RPC exists but no scheduler is
  added in this source-only change.
- A duplicate request returns 409 rather than replaying the original response;
  response replay would need stored response bodies and a separate privacy
  decision.
- Charge is capped at the reservation even if provider usage exceeds it; the
  excess is an anomaly for investigation, not a silent extra debit.
- Client-generated idempotency keys protect retries that reuse the same key;
  a brand-new user action intentionally gets a new key.

## G. Recommendation

Merge only after independent review and exact-head CI are green. Deploy later
as one coupled unit: migration plus all eight AI Edge Functions and
`_shared/guard.ts`, with a reconcile schedule/monitoring decision made before
credits are sold or granted at scale. Launch remains NO-GO for the separate
Phase 0 reasons (backup/PITR, App Store products, live Sandbox E2E).
