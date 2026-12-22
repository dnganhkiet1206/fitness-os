# ADR-0003: Sync and outbox for native iOS

*English translation of [`../0003-ios-sync-outbox.md`](../0003-ios-sync-outbox.md). The Vietnamese file is authoritative.*

- **Status:** Proposed (5 Oct 2026). Owner: lane A. Issue #225.

> **Addendum (29 Nov 2026, Master Audit D-03): §8 and §9 no longer match the code.**
> - **§9 (sign-out clears the Record queue)** changed by the owner's decision #241 option (b):
>   ending a session (sign-out, expired token, account switch) **parks** the queue instead of
>   clearing it — `Outbox.park()` drops only the in-flight attempt; records keep their `userId`
>   and are sent only under their owner's session. Only when the account is **deleted on the
>   server** are its records removed (`Outbox.purge(userId:)`, `SyncWorker.purge`, `OutboxStore.purge`).
> - **§8 (State layer is in memory only)** changed (AUD-29): pending State intents are now
>   persisted per account in `StateIntentStore` (`ASCNDStore/StateIntentStore.swift`, #930).
> - Moving the ADR to "Accepted" with these changes is the owner's call; the original text is history.

## Product contract (unchanged)

`native/docs/OFFLINE-POLICY.md` (owner decisions #65, #161, #165) is the contract. Native
implements exactly its **four layers** and **six classification questions**; this ADR only
describes *how* on iOS.

| Layer | When offline | Survives app kill |
|---|---|---|
| **Record** (`record`) | Queued, sent when online | Yes |
| **State** (`state`) | Applied on screen immediately; coalesced per key, last value wins, absolute values sent | Originally no (see addendum) |
| **Now** (`now`, default) | Rejected immediately | Nothing to lose |

## Evidence from the baseline (`fac9ac2`, `native/src/lib/offline-write.ts`)

- **Seven Record kinds:** water, workout, weight, meal, sleep, measurement, biometrics.
- **Server-side idempotency already exists:** new rows carry a client id sent with
  `upsert(…, {onConflict: 'id', ignoreDuplicates: true})`; weight / measurement / sleep upsert on
  `(user_id, date)`. Re-sending any number of times yields one row.
- **Order:** sent one by one in creation order (two writes for the same `(user_id, date)` must
  keep their order).
- **Permanent failures (never retried):** `PGRST*`, `42501`, `42703`, `23505`, `23503`, `23514`,
  `23502`, `22P02`, `22007`, `54000`, `CR001`, records of another account, records this build
  cannot read.
- **Retry:** offline → wait without counting; other errors → up to 3 retries, backoff
  `min(1000·2^n, 30000)` ms.
- **Known hole in the baseline (`:729`):** killing the app during a retry **lost the record**,
  because the queue lived in a TanStack cache persisted on a timer, not per write.

## Decision

1. **Storage: SQLite via GRDB 7** in a separate target `ASCNDStore` — the only third-party
   dependency of the data layer. The outbox needs durable writes (WAL + transactions), correct
   head-of-queue under concurrency, and versioned migrations.
2. **Outbox logic is pure values in `ASCNDCore/Sync`** — classification, error taxonomy, retry
   schedule, next-job selection, State coalescing. No I/O; tested on Linux with golden vectors.
   `ASCNDStore` only persists; the network worker only sends; both **ask the core** what to do.
3. **Record writes go to SQLite before the UI says "saved"** — closes hole `:729`.
4. **Idempotency key = client-generated UUID v4**, created once with the record and reused on every
   resend. No new server migration needed; add an `idempotency_keys` table only if a Record
   operation ever goes through a non-idempotent RPC.
5. **One sequential lane** for the whole Record queue (per-entity lanes only if measured congestion).
6. **Error classification and retry exactly as above**, defined in **one** place and locked by vectors.
7. **Permanent failures** leave the queue and the user is told, as in the baseline; the record is
   kept in a local `outbox_dead` table for diagnosis.
   **Amended 2026-12-22.** The rule above dropped a finished workout after about 7 seconds of server trouble and never
   sent it again. Now "the server could not answer" (no code, `PGRST000` to `PGRST003`, SQLSTATE classes `08`, `53`,
   `57`) is **transient** with 20 retries instead of 3, a deliberate difference from the baseline. A record that ran out
   of retries (`exhausted`) is not a refused one: it still counts as unsent, still shows in history, is never pruned,
   and goes back to the queue in creation order on launch, foreground, reconnect or sign-in. An edit or delete of a row
   always follows the write of that row, even while that write waits in `outbox_dead`.
8. **State layer: in memory only** (superseded — see addendum). Coalesce on `(entity, field)`,
   skip sending when equal to the server, one flight per key, stale replies never overwrite newer ones.
9. **Account switch:** records carry `userId`; another account's records are permanent failures,
   never sent under a different session. Sign-out cleared the queue as in the baseline (superseded — see addendum).

## Alternatives considered

| Option | Why not |
|---|---|
| SwiftData | `ModelContext` is not `Sendable`; head-of-queue under concurrency is hand-built; migrations and debugging are hard to control. |
| JSON file / UserDefaults | Rewrites the whole file, no transactions — the exact cause of hole `:729`. |
| Raw SQLite C API | No dependency, but WAL, migrations and concurrency must be hand-written. |
| Core Data | Heavy, older API, same concurrency issues. |

Trade-off of GRDB: one dependency, open source and stable for years, imported only by `ASCNDStore`.

## Assumptions to review

- **Deliberate deviation from baseline code, matching the spec:** TanStack also counts offline
  errors toward `failureCount`, so offline ×3 then a 5xx dropped a record — contrary to the
  offline policy. Native counts only non-offline transient errors toward the 3-retry budget;
  backoff still grows on every error.
- The permanent-error list is copied from the baseline; new server codes (like CR001 on 4 Oct)
  are added in **one** place in the core, with a vector.
- `42501` is permanent as in the baseline; auth must refresh the token **before** the worker
  sends, so an expired session never turns into a lost record.
