# Env / deploy runbook (names only — no secret values)

> Manifest of every environment variable name the backend and client read,
> the order a deploy must follow, and how to roll back. **Names only: never
> paste a value into this file, a PR, an issue, or a log.** Values live in
> Supabase secrets / App Store Connect / the operator's vault.
>
> This runbook does not authorise a deploy, a production migration, App
> Store Connect changes, or pricing/product decisions. Each of those needs
> Kiệt's explicit approval for that step. Launch stays NO-GO until the
> Phase 0 gates (backup/PITR proof, billing deploy, live Sandbox E2E) pass.

## 1. Manifest

### Platform-injected (do not set as secrets)

| Name | Read by | Notes |
|---|---|---|
| `SUPABASE_URL` | Edge Functions | Identity of the project hosting the function. |
| `SUPABASE_ANON_KEY` | Edge Functions (`_shared/guard.ts`) | RLS-bound client in `requireUser`. |
| `SUPABASE_SERVICE_ROLE_KEY` | Edge Functions | Service-role client; never shipped to the app. |

### Database override (optional; normally unset)

| Name | Rule |
|---|---|
| `ASCND_DB_URL` | All-or-none with the two below. Must be `https://<project-ref>.supabase.co`. |
| `ASCND_DB_ANON_KEY` | JWT `ref` must equal the URL project ref; `role` must be `anon`. |
| `ASCND_DB_SERVICE_KEY` | JWT `ref` must equal the URL project ref; `role` must be `service_role`. |

Setting any one without all three, an `http://` URL, or a key from another
project fails closed in `resolveDbConfig` (`_shared/guard.ts`) before any
client is built or key sent. Unset all three to return to the platform
identity. Opaque (non-JWT) keys cannot prove their project ref and are
rejected as an override.

### AI provider (`_shared/ai.ts`)

| Name | Required? | Notes |
|---|---|---|
| `ASCND_AI_KEY` | Yes, with URL | No built-in fallback provider; missing either half disables that provider. |
| `ASCND_AI_URL` | Yes, with key | Must be an HTTPS provider URL or the provider is skipped. |
| `ASCND_AI_MODEL` | No | Code default exists. |
| `ASCND_AI_VISION_MODEL` | No | Code default exists; used by `scan-food`. |
| `ASCND_AI_REASONING_EFFORT` | No | Sent only when set. |
| `ASCND_AI_TIMEOUT_MS` | No | Invalid values fall back to the code default and log. |
| `ASCND_AI_KEY_2` + `ASCND_AI_URL_2` | Pair, optional | Fallback provider; tried only on provider faults. |
| `ASCND_AI_MODEL_2` / `ASCND_AI_VISION_MODEL_2` | No | Default to the primary models. |
| `ASCND_AI_KEY_3` + `ASCND_AI_URL_3` | Pair, optional | Second fallback provider. |
| `ASCND_AI_MODEL_3` / `ASCND_AI_VISION_MODEL_3` | No | Default to the primary models. |
| `LOVABLE_API_KEY` | **Forbidden** | Removed default; system-check flags it if present. |

### AI result recovery (`_shared/result_store.ts`, optional)

| Name | Required | Notes |
|------|----------|-------|
| `ASCND_RESULT_KEY` | Optional | Base64 of 32 random bytes (AES-256-GCM). Unset or malformed → no results stored; duplicates answer the old `409 duplicate_operation`. Generate with `openssl rand -base64 32`. |
| `ASCND_RESULT_KEY_ID` | Optional | 1–32 of `[A-Za-z0-9._-]`, default `k1`. Changing it makes stored results unreadable (they expire within 24 h anyway). |

Needs migration `20261212130000_ai_operation_results` applied first. Design: `apps/ios/docs/AI_RESULT_RECOVERY_DESIGN.md`.

### Billing / Apple (`verify-purchase`, `store-webhook`, `_shared/apple*.ts`)

Required before either billing function is deployed (system-check enforces
the names once a billing function is live; before that, absence is correct):

| Name | Notes |
|---|---|
| `PRODUCT_ID_PLUS` | Must differ from Max; must match the client product id. |
| `PRODUCT_ID_MAX` | Must differ from Plus; must match the client product id. |
| `APPLE_ENV` | Exactly `production` or `sandbox`; one trust domain per backend. |
| `APPLE_BUNDLE_ID` | App bundle id; JWS identity check. |
| `APPLE_APP_ID` | Required in Production; optional in Sandbox. |
| `APPLE_KEY_ID` | App Store Connect API key id. |
| `APPLE_ISSUER_ID` | App Store Connect issuer id. |
| `APPLE_PRIVATE_KEY` | The `.p8` contents. Server-only; rotate if ever exposed. |

### Sign in with Apple revocation (optional group, all-or-none)

`APPLE_SIGNIN_TEAM_ID`, `APPLE_SIGNIN_KEY_ID`, `APPLE_SIGNIN_PRIVATE_KEY`,
`APPLE_SIGNIN_CLIENT_ID` — if any is missing, token revocation on account
deletion is skipped and logged; a partial group is flagged by system-check.

### Client build config (`apps/ios/Config/Backend.xcconfig` → Info.plist)

| xcconfig name | Info.plist key | Notes |
|---|---|---|
| `ASCND_SUPABASE_HOST` | `ASCNDSupabaseURL` | Host only; scheme added in `project.yml`. |
| `ASCND_SUPABASE_KEY` | `ASCNDSupabaseKey` | Publishable/anon key only — never service-role. |
| `ASCND_PRODUCT_ID_PLUS` | `ASCNDProductIDPlus` | Empty = store not open; must match `PRODUCT_ID_PLUS`. |
| `ASCND_PRODUCT_ID_MAX` | `ASCNDProductIDMax` | Empty = store not open; must match `PRODUCT_ID_MAX`. |

Both product ids must be present and distinct on client and server, or the
store is invalid-configuration (no sample prices, no purchase path).

### CI / system-check only (GitHub Actions secrets, names only)

`SUPABASE_ACCESS_TOKEN`, `SENTRY_AUTH_TOKEN`, `POSTHOG_PERSONAL_API_KEY` —
read-only reporting; see `SYSTEM_CHECK.md`. These are not Edge Function
secrets and must not be copied into Supabase.

## 2. Deploy order

Do not reorder coupled steps. Record the exact commit SHA being deployed.

1. **Preconditions.** CI green on the exact head; backup/PITR state known
   (Phase 0 gate — on the Free plan there is no automated backup/PITR proof,
   so a production migration needs Kiệt's explicit risk call). Confirm which
   migrations are already applied vs in repo (system-check reports this).
2. **Secrets first (names only in the report).** Set/verify the groups in
   §1 that the new code needs — AI pair, billing group before billing
   functions, `ASCND_DB_*` only as a complete matching triple. Never deploy
   code that requires a secret name that is not set yet.
3. **Migrations + coupled functions together.**
   - Credits reservation (`20261210000000`): apply with all eight AI
     functions (`ai-coach`, `ai-coach-memory`, `ai-log-parse`,
     `ai-meal-suggest`, `ai-smart-nudges`, `ai-weekly-review`, `body-check`,
     `scan-food`) and `_shared/guard.ts` — neither side first.
   - Entitlement enforcement (`20261209200000`): only together with billing
     deploy + real product configuration, or Free accounts are limited with
     no purchase path.
   - Billing chain (ownership/ordering/dedupe/cross-chain/residual
     migrations): apply with `verify-purchase` + `store-webhook` and the
     billing secret group; the RPC signatures change across these steps.
   - Health-metrics columns (`20261209120000`, `20261209160000`): before or
     with the app/Edge build that writes them.
4. **Remaining functions.** Deploy the rest from the same commit so
   `_shared/*` does not drift between functions (system-check diffs deployed
   code against the repo).
5. **Client config last.** Fill `ASCND_PRODUCT_ID_PLUS/MAX` only when the
   server group and App Store Connect products agree; an app build with
   product ids against an undeployed/unconfigured server must not ship.
6. **Verify (read-only).** Run system-check; probe expectations for
   `POST {}` without a token: `401` for every `requireUser` function
   (including `verify-purchase`), `200` ack for `store-webhook` (no
   `signedPayload` = ignored). A `200` webhook probe does **not** prove
   billing secrets are set — the secret-name check does. Then Sandbox E2E
   (purchase/verify/restore/renew/expire/refund/revoke) before any launch
   claim; merged or deployed source is not Sandbox proof.

## 3. Rollback

- **Stop first.** Halt further steps; note the deployed SHA, applied
  migration versions, and which secret *names* changed (never values).
- **Functions:** redeploy the previous known-good commit's functions as one
  set (shared `_shared/*` included). Do not mix old handlers with new
  `_shared` code.
- **Secrets:** restore the previous set of names from the vault; remove a
  partial group rather than leaving it half-set (`ASCND_DB_*`, AI fallback
  pairs, Apple sign-in group). If a value may have been exposed, rotate it
  at the provider — restoring the old value is not a rollback.
- **Client:** ship a build with product ids emptied to close the store
  (paywall shows not-open) rather than pointing it at a rolled-back server.
- **Migrations:** no down-migrations are provided. Prefer a forward fix;
  restoring the database from backup is a production data decision for
  Kiệt, and is only possible to the extent a verified backup exists
  (Phase 0: currently unproven on Free). Never hand-edit entitlement or
  ownership rows to simulate a rollback — ownership is permanent by design.
- **Re-verify** with system-check + probes after any rollback, and report
  what was NOT RUN / NOT VERIFIED.
