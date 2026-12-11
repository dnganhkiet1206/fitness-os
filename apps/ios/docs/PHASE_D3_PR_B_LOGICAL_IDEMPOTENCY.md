# Phase D.3 PR B — Logical-operation idempotency

A logical operation is one user intent, not one transport attempt. Retries of
that intent reuse its operation ID; a new user action mints a new ID.

## Scope

- iOS `EdgeCaller` and `CoachStream` require an `operationID`. Coach retry,
  coach-memory pending-learn retry, and SmartNudges automatic retry reuse the
  ID created for the logical operation. One-shot AI actions mint at the call
  site, never inside the transport caller.
- All eight AI Edge Functions pass the parsed request body to `aiGate`.
  The guard stores only `SHA-256(kind + canonical JSON body)` as
  `payload_fingerprint`; canonical JSON sorts object keys and preserves array
  order. The payload itself is not stored.
- Migration `20261210210000_pr_b_logical_idempotency.sql` binds the existing
  `(user_id, idempotency_key)` reservation to that fingerprint and replaces
  the reserve RPC with a service-role-only four-argument version.
- Identical replay returns `duplicate_<status>` and the handler answers
  `409 duplicate_operation`: no second provider dispatch, quota burn, hold, or
  credit movement. This is not response replay; the original response is not
  stored or returned again.
- Reusing a key for another kind or payload returns `conflict`, flags the
  original reservation anomaly, and likewise moves nothing.
- Pre-PR-B reservations have `NULL` fingerprint. Replay conflicts instead of
  guessing that the payload was identical.
- Malformed/missing key or fingerprint fails closed.

## Explicitly unchanged

- Balance, hold, settlement, release, quota amounts, refund, revoke,
  adjustment, issuance, pricing, expiry, write-off, and retention.
- PR A provider-attempt evidence. No provider idempotency key is sent and no
  provider lookup path exists, so ambiguous provider execution still cannot
  always be resolved automatically.

## Deploy coupling

Apply the migration together with all eight AI Edge Functions and
`_shared/guard.ts`, plus the iOS build carrying logical operation IDs. The old
three-argument reserve RPC is dropped: old functions fail closed, and new
functions fail closed without the migration.

## Verification

- SQL reservation tests: identical replay, kind conflict, payload conflict +
  anomaly, malformed fingerprint, legacy NULL fingerprint, RPC authority.
- True multi-session PostgreSQL concurrency: same key/same payload yields one
  reserved + one duplicate; same key/different payload yields one reserved +
  one conflict, one reservation, one quota increment.
- Deno: canonical JSON and fingerprint stability/kind/payload separation.
- Swift: coach, coach-memory, and SmartNudges retries retain operation ID;
  coach request carries it as `Idempotency-Key`.
- NOT RUN in PR B: production migration/deploy, live provider dispatch,
  provider lookup/billing reconciliation, App Store Connect, Sandbox E2E,
  simulator/device.
