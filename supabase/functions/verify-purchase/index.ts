import { serve } from "https://deno.land/std@0.168.0/http/server.ts";
import { createClient } from "https://esm.sh/@supabase/supabase-js@2.119.0";

import {
  AppleConfigurationError,
  AppleIndeterminateError,
  AppleUnavailableError,
  appleEnvironment,
  appleStateChronology,
  configuredBundleId,
  entitlementFrom,
  resolveEntitlementTransaction,
  subscriptionLifecycle,
  validateAppleTransactionChain,
} from "../_shared/apple.ts";
import { AppleJwsVerificationError } from "../_shared/apple_jws.ts";
import { claimRateLimit, corsHeaders, json, postOnly, readJsonBody, requireUser } from "../_shared/guard.ts";

/**
 * The client says it bought something; this decides whether it did.
 *
 * ── the only two things that matter here ──
 *
 * 1. The transaction is real, because we ask Apple rather than the caller.
 * 2. The transaction is *this caller's*, because Apple stores the
 *    `appAccountToken` the app set at purchase time and we compare it to the
 *    authenticated user id.
 *
 * Without (2) the whole thing is theatre. A transaction id is not a secret —
 * it appears in receipts, in support emails, in anybody's own purchase history
 * — so "Apple confirms this transaction exists" would grant a subscription to
 * whoever pasted one in. The token is what makes the answer about a person
 * rather than about a purchase.
 *
 * ── a generous per-user rate limit, not a quota ──
 *
 * Every other function here is behind `claimCall` because it spends money on a
 * model. This one costs HTTPS calls to Apple and is how somebody who has paid
 * gets what they paid for, so the ceiling (30/hour/user, hardcoded in
 * `claim_edge_rate_limit`) sits far above any restore flow: it exists to stop
 * a script burning this app's Apple API quota, not to ration a paying
 * customer with a new phone. A caller can only exhaust their own bucket.
 */
const MAX_BODY_BYTES = 4096;
const UUID_RE = /^[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}$/;

serve(async (req) => {
  if (req.method === "OPTIONS") return new Response(null, { headers: corsHeaders });
  const method = postOnly(req);
  if (method) return method;

  try {
    const caller = await requireUser(req);
    if (caller instanceof Response) return caller;
    const { userId } = caller;

    const body = await readJsonBody(req, MAX_BODY_BYTES);
    if (body instanceof Response) return body;
    const transactionId = typeof body?.transactionId === "string" ? body.transactionId.trim() : "";
    if (!transactionId || transactionId.length > 64) {
      return json({ error: "transactionId required" }, 400);
    }

    const rateClaim = await claimRateLimit(`verify:${userId.toLowerCase()}`);
    if (rateClaim === "unavailable") {
      return json({ error: "Could not verify purchase. Please try again." }, 503);
    }
    if (rateClaim === "limited") {
      console.warn("billing_event category=rate_limited");
      const retryAfter = Math.max(
        1,
        3600 - (Math.floor(Date.now() / 1000) % 3600),
      );
      return new Response(
        JSON.stringify({ error: "Too many verification attempts. Please try again later." }),
        {
          status: 429,
          headers: {
            ...corsHeaders,
            "Content-Type": "application/json",
            "Retry-After": String(retryAfter),
          },
        },
      );
    }

    /*
      Two answers: the transaction the caller named, which is what proves whose
      purchase this is, and the subscription's *current* state, which is what
      gets written down.

      They are not the same when the client sends an older transaction id — and
      it can, because restoring hands back the whole purchase history. Deciding
      on the named transaction meant a restore could downgrade the person doing
      it: measured against this handler, `verify-purchase` with last period's id
      wrote `free` over an active `max`. See `_shared/apple.ts`.
    */
    const resolved = await resolveEntitlementTransaction(transactionId);
    if (!resolved) return json({ error: "Transaction not found" }, 404);
    const { identity: tx, current, status, renewalInfo } = resolved;

    /*
      The check the whole function exists for.

      Apple returns `appAccountToken` lower-cased; the comparison is
      case-insensitive so a UUID that round-tripped through StoreKit still
      matches. A transaction with no token at all is refused rather than
      trusted: it means the purchase was made without linking an account, and
      there is no way to tell whose it is.
    */
    const token = tx.appAccountToken?.toLowerCase();
    if (!token) {
      console.warn("appAccountToken missing");
      return json({ error: "This purchase belongs to another account", code: "ownership_conflict" }, 403);
    }
    /*
      And the *current* period has to be the caller's too, not only the one they
      named. `appAccountToken` is set per purchase, so a subscription resumed
      while somebody else was signed in carries their token now. Checking only
      the named transaction would authorise on one person's purchase and then
      write down another person's subscription.
    */
    const currentToken = current.appAccountToken?.toLowerCase();
    if (!currentToken) {
      console.warn("appAccountToken missing on current period");
      return json({ error: "This purchase belongs to another account", code: "ownership_conflict" }, 403);
    }

    const environment = appleEnvironment();
    const bundleId = configuredBundleId();
    const chain = validateAppleTransactionChain(tx, current, bundleId, environment);
    if (chain !== "valid") {
      console.warn("Apple transaction chain rejected", chain);
      return json({ error: "Transaction could not be verified for this account", code: "invalid_transaction" }, 400);
    }

    const admin = createClient(
      Deno.env.get("SUPABASE_URL")!,
      Deno.env.get("SUPABASE_SERVICE_ROLE_KEY")!,
    );

    /*
      A token that is not the caller's is refused, with one exception
      (20270102130000): the token names an account that was deleted, and the
      caller signed in with the same Apple ID as that account. Then the chain
      moves to the caller, once; `adopt_deleted_apple_chain` checks all of it
      in the database. A chain owned by a living account never moves.
    */
    const foreign = [...new Set([token, currentToken])].filter((t) => t !== userId.toLowerCase());
    if (foreign.length > 1 || (foreign.length === 1 && !UUID_RE.test(foreign[0]))) {
      console.warn("appAccountToken mismatch");
      return json({ error: "This purchase belongs to another account", code: "ownership_conflict" }, 403);
    }
    if (foreign.length === 1) {
      const { data: adopted, error: adoptErr } = await admin.rpc("adopt_deleted_apple_chain", {
        p_user_id: userId,
        p_token: foreign[0],
        p_bundle_id: bundleId,
        p_environment: environment,
        p_original_transaction_id: current.originalTransactionId.trim(),
      });
      if (adoptErr) {
        console.error("adopt_deleted_apple_chain failed", adoptErr.code ?? "unknown");
        return json({ error: "Could not verify purchase. Please try again." }, 503);
      }
      if (adopted !== "adopted" && adopted !== "owned") {
        console.warn("appAccountToken mismatch");
        return json({ error: "This purchase belongs to another account", code: "ownership_conflict" }, 403);
      }
      console.log(`billing_event category=deleted_chain_${adopted}`);
    }

    const ent = entitlementFrom(current, status, renewalInfo);
    if (ent === "indeterminate") {
      console.warn("Apple subscription state incomplete; preserving prior entitlement");
      return json({ error: "Subscription state unavailable; retry verification" }, 503);
    }
    if (ent === "unconfigured" || ent === "unknown_product") {
      /* Writing `free` because this server cannot map Apple's product would
         cancel a subscription somebody is paying for. */
      console.error(
        ent === "unconfigured"
          ? "PRODUCT_ID_PLUS/PRODUCT_ID_MAX incomplete or invalid — refusing to write"
          : "Apple product is not mapped to a tier — refusing to write",
      );
      return json({ error: "Store not configured" }, 500);
    }

    const eventAt = appleStateChronology(current, renewalInfo);
    if (!eventAt) {
      console.warn("billing_event category=invalid_event reason=missing_chronology");
      return json({ error: "Subscription state unavailable; retry verification" }, 503);
    }

    const tier = ent?.tier ?? "free";
    const expiresAt = ent?.expiresAt ?? null;
    const { data: applied, error } = await admin.rpc("apply_apple_entitlement", {
      p_user_id: userId,
      p_bundle_id: bundleId,
      p_environment: environment,
      p_original_transaction_id: current.originalTransactionId.trim(),
      p_tier: tier,
      p_expires_at: expiresAt,
      p_allow_claim: true,
      p_transaction_id: current.transactionId.trim(),
      p_event_at: eventAt,
    });
    if (error) {
      console.error("apple entitlement apply failed", error.code ?? "unknown");
      return json({ error: "Could not save entitlement" }, 500);
    }
    if (applied === "ownership_conflict") {
      console.warn("billing_event category=ownership_conflict");
      return json({ error: "This purchase belongs to another account", code: "ownership_conflict" }, 409);
    }
    if (applied === "stale_event") {
      // A newer Apple observation already landed; retrying re-fetches
      // current state instead of reporting this stale one as the answer.
      console.warn("billing_event category=stale_event_ignored");
      return json({ error: "Subscription state unavailable; retry verification" }, 503);
    }
    const state = subscriptionLifecycle(status, current);
    if (applied === "duplicate") {
      console.log("billing_event category=idempotent_retry");
      return json(ent ? { tier: ent.tier, expires_at: ent.expiresAt, state } : { tier: "free", state });
    }
    if (applied === "sandbox_over_production_blocked") {
      return json({ error: "Sandbox purchase cannot change a production entitlement", code: "sandbox_over_production" }, 409);
    }
    if (applied !== "applied") {
      console.error("apple entitlement apply returned unexpected state");
      return json({ error: "Could not save entitlement" }, 500);
    }
    return json(ent ? { tier: ent.tier, expires_at: ent.expiresAt, state } : { tier: "free", state });
  } catch (e) {
    /* Apple could not answer. Nothing was written, and 404 "Transaction not
       found" would be a lie that sends a paying customer to support. */
    if (e instanceof AppleJwsVerificationError) {
      console.warn("billing_event category=invalid_event reason=jws_verification");
      return e.retryable
        ? json({ error: "Could not verify purchase. Please try again." }, 503)
        : json({ error: "Transaction could not be verified for this account", code: "invalid_transaction" }, 400);
    }
    if (e instanceof AppleConfigurationError) {
      console.error("verify-purchase configuration error");
      return json({ error: "Store not configured" }, 500);
    }
    if (e instanceof AppleUnavailableError) {
      console.error("verify-purchase:", e.message);
      return json({ error: "Could not reach the App Store. Please try again." }, 503);
    }
    /* Apple answered 200 with an unusable body (malformed JSON, missing
       signed payload, no matching subscription entry): indeterminate, so
       nothing was written and the client retries instead of being told the
       purchase does not exist. */
    if (e instanceof AppleIndeterminateError) {
      console.warn("billing_event category=indeterminate_apple_response");
      return json({ error: "Subscription state unavailable; retry verification" }, 503);
    }
    console.error("billing_event category=transient_failure", e instanceof Error ? e.name : "unknown");
    return json({ error: "Internal error" }, 500);
  }
});
