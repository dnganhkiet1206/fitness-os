# Critical Credits Bug Fix Audit — 2026-12-10

Initial HEAD: `b3ea96ee37358428d5e6c2afc906ac9cf7a6a380`.
PR #1116 is excluded; no file in its diff is changed by this audit branch.
No production, deploy, production migration, secret, or billing change.

## Fixed

- Provider evidence: `recordTokens` settles only after completed-attempt
  evidence returns `recorded`. Conflict/invalid/RPC failure/timeout after
  retries, or a missing attempt id, blocks settlement and holds the
  reservation `uncertain` with `evidence_unresolved`. It is never released
  known-failed. Earlier accepted/rejected/unknown evidence failure taints the
  outcome uncertain.
- Logical retry: BodyCheck, WeeklyReview, and SmartNudges retain the logical
  operation UUID for manual retry of the same payload/key and mint a new UUID
  after success or payload change. SmartNudges automatic retry already did.
- Provider identity: evidence label is `ASCND_AI_PROVIDER_ID[_2|_3]` when a
  valid configured ID exists, otherwise the endpoint hostname. It is no longer
  slot-derived `provider_N`; keys/prompts are not recorded. Old rows remain
  readable unchanged.

## Blocked / owner decision

- MealSuggestCard and ScanFoodView still mint `UUID()` per load/analyze, but
  both files are in PR #1116's diff and this audit is forbidden to touch them.
  A transport-layer body-hash substitution was rejected: it cannot distinguish
  retry from a new intentional identical operation. Fix after #1116 lands or
  in its owning branch.
- Cascade deletion: `ai_credits`, reservations, ledger, and provider attempts
  cascade from `auth.users`; ledger/attempts also cascade from reservations.
  Account deletion therefore deletes accounting/provider evidence. Retention,
  legal basis, anonymized tombstone shape, and deletion UX require owner/legal
  policy; not implemented here.
- Duplicate result recovery: duplicate returns 409 without dispatch, but no
  stored AI result/operation-result lookup exists. Safe recovery needs a
  designed result store/status API with ownership, expiry/retention, payload
  privacy, streaming semantics, and uncertain-state behavior. Not implemented
  as an ad-hoc schema in this bugfix.
- D3-01 ledger: current ledger records reserved/settled/released/uncertain
  reservation events, not issuance/expiry/refund/revoke/adjustment movements,
  lots, source/destination buckets, or actor/reason. It cannot reconstruct
  legacy balance. PR C substrate remains required.
- D3-02 crash window: states are created/dispatching/accepted/completed/
  rejected/unknown/reconciled. `dispatching` does not prove provider receipt;
  crash after provider execution remains uncertain. No provider lookup or
  provider idempotency proof exists in current integration.
- D3-03 cost vs charge: provider cost fields are separate and unknown stays
  null/unknown; user charge is capped reservation usage. Ambiguous fallback
  can create provider cost above user charge. Commercial absorption/refund
  policy remains owner-owned.
- D3-04 legacy: legacy balance is preserved without fabricated history, but
  lots/opening event/invariant reconstruction are not implemented. PR D
  dry-run/backfill remains required.

## Verdict

CONDITIONAL — safe P1/P2 fixes above are implemented, but MealSuggest/ScanFood
retry is blocked by PR #1116 exclusion and retention/result-recovery/D3 policy
blockers remain. Not production-ready; launch remains NO-GO.
