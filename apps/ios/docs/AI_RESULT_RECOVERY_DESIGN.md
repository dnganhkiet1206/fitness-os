# AI result recovery on duplicate operations — design proposal (NOT implemented)

**Status:** proposal for Kiệt's decision, 2026-12-12. No schema, Edge Function or
app code in this change. Follows CRITICAL_CREDITS_BUGFIX_AUDIT_2026-12-10
("Duplicate result recovery … needs a designed result store").

## Problem

Since PR B, a retry of the same logical operation (same `Idempotency-Key`, same
payload fingerprint) answers `409 duplicate_operation` and never dispatches a
second time. That protects money, but the user loses the answer when the first
response was lost on the wire (app killed, network drop after the provider
finished): the reservation is `settled` (charged) and the retry only gets 409.

## Goal

A retry of a **completed** operation returns the **same** result, with no
provider call, no quota burn and no credit movement. A retry of an operation
still **in flight** gets "still working, try again shortly". Anything else
behaves exactly as today.

## Proposed design

1. **Table `ai_operation_results`** (service role only, no client policy):
   `reservation_id` (PK, FK → `ai_credit_reservations`, cascade), `user_id`,
   `kind`, `content_type`, `body` (`bytea`, encrypted — see decision D2),
   `body_sha256`, `byte_size` (capped, e.g. ≤ 64 KB), `created_at`,
   `expires_at`.
2. **Write**: the handler stores the final response body in the same step that
   settles the reservation (one RPC: `settle_ai_operation_with_result`), so a
   charged operation always has its result and an unsettled one never does.
3. **Read on duplicate**: `aiGate` already returns `duplicate` + the
   reservation id. The handler then calls `fetch_ai_operation_result(user_id,
   reservation_id)`:
   - result found and not expired → `200` with the stored body and header
     `Idempotent-Replay: true`;
   - reservation `reserved` / `uncertain` → `409 operation_in_progress` with
     `Retry-After`;
   - expired or released → today's `409 duplicate_operation`.
4. **Ownership**: lookup is always by `(user_id, reservation_id)` taken from the
   verified JWT; a key from another account cannot reach a result.
5. **Sweep**: `purge_expired_ai_operation_results(limit)` deletes past
   `expires_at`, run by the existing reconcile schedule.
6. **App**: `EdgeCaller` treats `Idempotent-Replay: true` like a normal 200;
   `operation_in_progress` retries with backoff under the same operation ID.

## Streaming (`ai-coach`)

The coach answer streams. Proposal: store only the **final assembled text**
after the stream completes and settles; a duplicate after completion receives
it as a single non-streamed JSON body (the app's `CoachStream` would need a
whole-message path for this — not checked). Mid-stream duplicates get
`operation_in_progress`.
Coach chat is retired from the app (M6), so this may be dropped entirely —
see D4.

## Decisions needed from Kiệt

| # | Question | Options | Recommendation |
|---|----------|---------|----------------|
| D1 | How long to keep a result | 10 min / 24 h / 7 d | **24 h**: covers app restarts and bad networks; short enough that the store is not a second copy of the user's data |
| D2 | Protect stored bodies (they hold health / meal data) | plain `jsonb` behind RLS / `pgsodium` column encryption / don't store body, store only a pointer to the row the feature already saves | **Encrypt** (or pointer where the feature already persists its result, e.g. weekly review) |
| D3 | Which kinds | all eight / only charged (overage) operations / only one-shot kinds | **All one-shot kinds** (scan-food, meal-suggest, weekly-review, body-check, log-parse, smart-nudges, coach-memory) |
| D4 | Coach streaming | final text replay / exclude coach | **Exclude** while chat is retired |
| D5 | Account deletion | cascade with the user (like credits today) | **Cascade** — results are user data, not accounting evidence |

## What does NOT change

Balance, reservation, settlement, quota, pricing, PR A attempt evidence, PR C
movements. A replay never creates a ledger or movement row.

## Verification plan (when approved)

SQL: write-with-settle atomicity, owner isolation, expiry, in-progress vs
completed vs released replies, purge bound. Deno: handler replay path per kind,
header, size cap. Swift: `EdgeCaller` replay and in-progress retry keep the
operation ID. Concurrency: duplicate racing the settle sees either in-progress
or the full result, never a partial body.
