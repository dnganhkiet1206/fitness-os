# Phase D.3 PR A — Provider-attempt evidence

Provider attempts are evidence about what ASCND may have dispatched and what
a provider reported. They are not user-credit movements and never change a
balance, hold, quota, refund, or entitlement.

## Scope

- Migration `20261210110000_pr_a_provider_attempt_evidence.sql` adds
  `ai_credit_provider_attempts` with RLS + FORCE RLS and no client access.
- Service-role-only RPCs begin an attempt, mark it dispatching, and record
  response/usage/cost evidence idempotently.
- All eight AI Edge Functions pass a reservation-bound recorder into
  `callAI`. Every provider fetch, including 503 retries and fallback, first
  persists `created`, then transitions to `dispatching`.
- If evidence cannot be persisted, `callAI` does not dispatch. A first
  evidence failure is known-failed; an evidence failure after an uncertain
  dispatched attempt remains uncertain for accounting.
- Captured evidence: reservation, user, attempt number, provider slot/label,
  model, dispatch state, provider request ID when a common header is present,
  HTTP status, bounded error category, prompt/completion/total tokens when
  reported, usage state, cost state, timestamps, evidence reference, anomaly.
- No prompt, API key, raw provider payload, or secret is stored.
- Provider cost unknown remains `NULL` with `cost_state='unknown'`; it is
  never coerced to zero. `non_billable_proven` is a separate state.
- Conflicting non-null evidence returns `conflict`, sets `anomaly=true`, and
  does not overwrite the first recorded value.

## Explicitly unchanged

- User-credit balance, reservation hold, settlement, release, quota, refund,
  revoke, adjustment, issuance, pricing, expiry, write-off, and retention.
- Logical-operation idempotency and payload fingerprinting remain PR B.
- No provider idempotency key is sent and no provider lookup path exists in
  the current generic OpenAI-compatible integration. Ambiguous execution
  therefore still cannot always be resolved automatically.
- Fallback after an ambiguous attempt keeps the existing D.2-A behavior:
  success does not erase uncertainty; the reservation hold stays uncertain.

## Deploy coupling

Apply the migration together with all eight AI Edge Functions and
`_shared/{ai,guard}.ts`. New functions fail closed before dispatch if the
attempt RPCs are unavailable. Old functions must not run after the migration
because they would dispatch without evidence.

## Verification

- SQL: `supabase/tests/core/provider_attempts.test.sql`,
  `owner_rls.test.sql`, and `rpc_authority.test.sql`.
- Deno: `supabase/functions/_shared/provider_attempt_test.ts` covers
  fail-closed evidence, persistence before fetch, request-ID capture,
  uncertain fallback evidence, and usage extraction.
- NOT RUN in PR A: production migration/deploy, live provider dispatch,
  provider lookup/billing reconciliation, App Store Connect, Sandbox E2E,
  simulator/device.
