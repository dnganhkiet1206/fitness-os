# AI result recovery on duplicate operations — design and implementation

**Status:** implemented source-only on 2026-12-12, after Kiệt chose the recommended D1–D5
("Ok chọn D1–D5 theo đề xuất của bạn rồi làm luôn"). The migration is not applied and
the functions are not deployed anywhere; that still needs Kiệt's approval per step. The
proposal below is kept as written. Read **Implementation (2026-12-12)** at the end for
where the shipped code differs from it.

Follows CRITICAL_CREDITS_BUGFIX_AUDIT_2026-12-10 ("Duplicate result recovery … needs a
designed result store").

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

## Implementation (2026-12-12)

Decisions applied: **D1** 24 h · **D2** encrypted body · **D3** the seven one-shot kinds ·
**D4** ai-coach excluded · **D5** cascade with the account.

| Piece | Where |
|-------|-------|
| Table + 3 service-role RPCs | `supabase/migrations/20261212130000_ai_operation_results.sql` |
| Encrypt / store / replay | `supabase/functions/_shared/result_store.ts` |
| Handlers | the seven one-shot functions: `duplicate`/`conflict` → `duplicateResponse(gate)`; final 200 → `keepResult(gate, …)` |
| App | `EdgeFunction.classify`: `409 operation_in_progress` → `.timedOut` |
| Tests | `supabase/tests/core/ai_operation_results.test.sql` (R1–R8), 4 mutation cases in `reverse.py` (R4 has none: the table CHECK on `kind` blocks ai-coach even with the RPC branch removed), `_shared/result_store_test.ts`, `EdgeFunctionBusyTests` |

### Where it differs from the proposal

1. **No `settle_ai_operation_with_result`.** Settlement already happens inside
   `recordTokens`/`aiPayload`, before the handler has built its response (body-check
   even writes its row after that). So the result is stored in a **separate step**
   right before the handler returns: `store_ai_operation_result` accepts it only when
   the reservation is `settled` or `uncertain` (the provider answered). Storing is
   best-effort: if it fails, the first caller still gets the answer and a retry gets
   today's `409 duplicate_operation`. Consequence: a duplicate that lands between
   settle and store sees `gone` (409), not the result — the same as before this
   change, never a partial body.
2. **Encryption in the Edge Function, not `pgsodium`.** AES-256-GCM with WebCrypto.
   The key is the function secret `ASCND_RESULT_KEY` (base64 of 32 random bytes),
   with an optional `ASCND_RESULT_KEY_ID` (default `k1`). The database stores only
   `iv || ciphertext+tag`, the SHA-256 of the plaintext (checked after decryption)
   and the key id. The additional authenticated data binds each ciphertext to
   `(user_id, reservation_id, kind)`, so a row copied onto another reservation does
   not decrypt. No key set → nothing is stored and duplicates keep the old 409.
   Rotating the key id makes older rows unreadable (→ 409), which is acceptable for
   a 24 h store.
3. **`uncertain` is not "in progress".** Only a reservation still `reserved` answers
   `409 operation_in_progress` + `Retry-After: 5`. An `uncertain` one may have a
   stored result (the provider answered but usage was missing); without one it is
   `gone`.
4. **App wording.** `operation_in_progress` maps to `.timedOut` ("Koa trả lời quá
   lâu. Thử lại sau chút nhé") and not to `.rateLimited`, whose text says "AI đang
   quá tải" — Kiệt's 24/10 rule forbids saying "overloaded" when it is not. A
   replayed 200 needs no app change. Retrying under the **same** operation ID from
   MealSuggest / ScanFood: done 2026-12-14 with `RetryOperation` (ASCNDCore) — the ID is kept only
   after `.timedOut` / `.offline` / `.incomplete`, where the server may have finished; after a clear
   server error a retry starts a new operation, because the old ID would only ever get 409.
5. **Size cap** 96 KiB of ciphertext (plaintext ≤ 98 276 bytes); a bigger answer is
   simply not kept.
6. **Purge.** `purge_expired_ai_operation_results(limit)` exists but no schedule
   calls it yet — expired rows are already invisible to `fetch`. Wire it to the
   reconcile job when that job is scheduled.

### Deploy coupling

Apply the migration **before** deploying the seven functions + `_shared/{guard,result_store}.ts`
(the new code calls RPCs that must exist; if they don't, it degrades to the old 409, so
the reverse order is safe but useless). Set `ASCND_RESULT_KEY` to turn storing on. None of
this has been applied or deployed.
