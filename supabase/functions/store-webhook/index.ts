import { serve } from "https://deno.land/std@0.168.0/http/server.ts";
import { createClient } from "https://esm.sh/@supabase/supabase-js@2.119.0";

import {
  type AppleTransaction,
  AppleConfigurationError,
  AppleIndeterminateError,
  AppleUnavailableError,
  appleEnvironment,
  appleStateChronology,
  configuredBundleId,
  entitlementFrom,
  resolveEntitlementTransaction,
  validateAppleTransactionChain,
} from "../_shared/apple.ts";
import {
  AppleJwsVerificationError,
  appleJwsVerifier,
  signedPayloadHash,
} from "../_shared/apple_jws.ts";
import { claimRateLimit, corsHeaders, json, postOnly, readJsonCapped } from "../_shared/guard.ts";

/**
 * Apple telling us something changed — a renewal, a cancellation, a refund.
 *
 * ── this endpoint is unauthenticated, and that is fine ──
 *
 * It has to be: Apple's servers call it and they do not hold a user token. What
 * makes that safe is that **nothing in the request body is believed before
 * cryptographic verification** (Phase B4-02): the outer notification JWS and
 * its nested signed transaction are verified against Apple Root CA G3 with
 * Apple's official library, and only then are the notification UUID (for
 * deduplication) and transaction id read. The entitlement state itself is
 * still re-fetched from Apple over TLS and its signed payloads verified too,
 * so a forged POST is rejected before any state, chronology, or dedupe
 * record can be influenced.
 *
 * ── what a notification can and cannot do ──
 *
 * It can move an entitlement to whatever Apple currently says, including down
 * to `free` on a refund. It cannot invent a user: the row is found by
 * `appAccountToken`, the id the app attached at purchase, and a notification
 * about a transaction with no token or an unknown one is logged and dropped.
 *
 * ── it answers 200 to almost everything ──
 *
 * Apple retries non-2xx for days. A notification this server cannot act on is
 * not a failure Apple can fix by sending it again, so it is acknowledged and
 * logged. Only a genuine internal fault returns 500, where a retry might work.
 */

/** The shape a `user_id` has to have to name a row in `entitlements`. */
const UUID = /^[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}$/i;

/**
 * What this endpoint will read before it stops reading.
 *
 * Every other function here stands behind `requireUser`, so the only bodies
 * they ever parse belong to somebody who signed in. This one is open to the
 * internet by design, and it had no bound of any kind: an 8 MiB `signedPayload`
 * was base64-decoded and JSON-parsed in full — measured at 63 ms of a single
 * worker — and any string at all was then spent on an authenticated call to
 * Apple's API, whose rate limit belongs to this app's key.
 *
 * Apple's notifications are a few kilobytes and its transaction ids are short;
 * 64 KiB and the 64 characters `verify-purchase` already enforces are both far
 * above anything real and far below anything worth sending.
 */
const MAX_PAYLOAD = 64 * 1024;
/** The whole body: `{"signedPayload":"…"}` around a payload of at most
    MAX_PAYLOAD. Read with this ceiling, so an oversized body is refused before
    it is buffered (AUD-82), not measured after. */
const MAX_BODY = MAX_PAYLOAD + 4 * 1024;
const MAX_TXN_ID = 64;

serve(async (req) => {
  if (req.method === "OPTIONS") return new Response(null, { headers: corsHeaders });
  const method = postOnly(req);
  if (method) return method;

  try {
    /* A body that is not JSON did not come from Apple, and no number of retries
       will make it parse — so it is refused here rather than reaching the outer
       catch, which answers 500 and buys days of resends for a bad request. */
    const read = await readJsonCapped(req, MAX_BODY);
    if (read instanceof Response) return read;
    const body = read.value as { signedPayload?: unknown } | null;

    const signed = typeof body?.signedPayload === "string" ? body.signedPayload : "";
    if (!signed) return json({ ok: true, ignored: "no signedPayload" });
    if (signed.length > MAX_PAYLOAD) {
      console.warn("webhook signedPayload too large", signed.length);
      return json({ error: "Payload too large" }, 413);
    }

    /* B4-02: verify first, read second. Only a verified notification may
       name a transaction or a dedupe UUID; a forged payload cannot reserve
       a legitimate notification's UUID or influence any state. */
    const environment = appleEnvironment();
    const bundleId = configuredBundleId();
    const verifier = appleJwsVerifier(environment, bundleId);
    const payload = await verifier.verifyNotification(signed);
    const notificationUuid = payload.notificationUUID?.toLowerCase();
    if (!notificationUuid || !UUID.test(notificationUuid)) {
      console.warn("billing_event category=invalid_event reason=missing_notification_uuid");
      return json({ error: "Invalid notification" }, 400);
    }
    if (!payload.data?.signedTransactionInfo) {
      console.log("billing_event category=verified_no_transaction");
      return json({ ok: true, ignored: "no transaction" });
    }
    const nestedTx = await verifier.verifyTransaction<AppleTransaction>(
      payload.data.signedTransactionInfo,
    );
    if (payload.data.signedRenewalInfo) {
      await verifier.verifyRenewalInfo(payload.data.signedRenewalInfo);
    }
    const transactionId = nestedTx.transactionId;
    if (typeof transactionId !== "string" || !transactionId || transactionId.length > MAX_TXN_ID) {
      console.warn("billing_event category=invalid_event reason=no_transaction_id");
      return json({ ok: true, ignored: "no transaction" });
    }
    const notificationHash = await signedPayloadHash(signed);

    /* Coarse global bucket, claimed only now — after outer+nested JWS
       verification — so forged payloads cannot consume it and starve
       legitimate Apple notifications. It bounds Apple API spend from a
       genuine/replayed notification burst; 503 asks Apple to resend, so a
       throttled notification is delayed, never acknowledged-and-lost. */
    if ((await claimRateLimit("webhook:global")) !== "allowed") {
      console.warn("billing_event category=rate_limited");
      return json({ error: "Store unavailable; retry notification" }, 503);
    }

    /*
      The only statement in this function whose answer is trusted — and it asks
      about the *subscription*, not about the transaction the notification names.

      Apple retries for days, so a notification about last month's period can
      arrive after this month's renewal. Looking up that period returns that
      period: expired. Writing it down cancelled a paying customer.
      `resolveEntitlementTransaction` resolves through `originalTransactionId`
      to whatever Apple says is current, which makes the order notifications
      arrive in stop mattering — see `_shared/apple.ts`.
    */
    const resolved = await resolveEntitlementTransaction(transactionId);
    if (!resolved) {
      console.warn("webhook transaction not found at Apple");
      return json({ ok: true, ignored: "not found" });
    }
    const { identity, current, status, renewalInfo } = resolved;

    /*
      The row belongs to whoever owns the state being written into it, and that
      is `current` — not `identity`, which is only the transaction the *event*
      happened to name.

      `appAccountToken` is set per purchase, so a subscription that was resumed
      while a different account was signed in carries a different token on its
      current period than on an older one. Taking the row from `identity` and
      the tier from `current` writes one person's subscription onto another
      person's account. Measured, with a late notification for period 1:

          notification names tx-1 (token ALPHA), Apple says current is tx-2 (token BRAVO)
          → ALPHA row: max, expires in 28 days   BRAVO row: nothing

      There is no fallback to `identity`'s token: a current period with no token
      is an unlinked purchase, which is exactly what the next branch says.
    */
    const userId = current.appAccountToken?.toLowerCase();
    if (!userId) {
      console.warn("webhook transaction has no appAccountToken");
      return json({ ok: true, ignored: "unlinked purchase" });
    }
    /* A token that is not a uuid cannot name a row in `entitlements`, and no
       number of Apple retries will turn it into one. Acknowledged, not 500. */
    if (!UUID.test(userId)) {
      console.warn("webhook appAccountToken is not a user id");
      return json({ ok: true, ignored: "token is not a user id" });
    }

    const chain = validateAppleTransactionChain(identity, current, bundleId, environment);
    if (chain !== "valid") {
      console.warn("webhook Apple transaction chain rejected", chain);
      return json({ ok: true, ignored: "invalid transaction chain" });
    }

    const ent = entitlementFrom(current, status, renewalInfo);
    if (ent === "indeterminate") {
      console.warn("webhook Apple subscription state incomplete; preserving prior entitlement");
      return json({ error: "Subscription state unavailable; retry notification" }, 503);
    }
    if (ent === "unconfigured" || ent === "unknown_product") {
      /* Writing `free` here would cancel a paying subscriber because this
         server cannot map Apple's product, so nothing is written — and 500
         is right, because a retry after the config is fixed will work. */
      console.error(
        ent === "unconfigured"
          ? "PRODUCT_ID_PLUS/PRODUCT_ID_MAX incomplete or invalid — refusing to write"
          : "Apple product is not mapped to a tier — refusing to write",
      );
      return json({ error: "product mapping not configured" }, 500);
    }

    const eventAt = appleStateChronology(current, renewalInfo);
    if (!eventAt) {
      console.warn("billing_event category=invalid_event reason=missing_chronology");
      return json({ error: "Subscription state unavailable; retry notification" }, 503);
    }

    const admin = createClient(
      Deno.env.get("SUPABASE_URL")!,
      Deno.env.get("SUPABASE_SERVICE_ROLE_KEY")!,
    );

    // A webhook never establishes or transfers ownership. Authenticated
    // verify-purchase is the only initial-claim path; unknown chains are
    // acknowledged here and reconciled when the owner verifies/restores.
    const apply = (owner: string) => admin.rpc("apply_apple_entitlement", {
      p_user_id: owner,
      p_bundle_id: bundleId,
      p_environment: environment,
      p_original_transaction_id: current.originalTransactionId.trim(),
      p_tier: ent?.tier ?? "free",
      p_expires_at: ent?.expiresAt ?? null,
      p_allow_claim: false,
      p_transaction_id: current.transactionId.trim(),
      p_event_at: eventAt,
      p_notification_uuid: notificationUuid,
      p_notification_hash: notificationHash,
    });
    let { data: applied, error } = await apply(userId);
    /*
      The token names a deleted account. If that account's chain was adopted
      by a new account with the same Apple ID (20270102130000), renewals still
      carry the old token: write them to the chain's owner. The webhook still
      never claims or moves a chain; it only reads who owns it now.
    */
    if (error?.code === "23503") {
      const owner = await admin.rpc("apple_chain_owner", {
        p_bundle_id: bundleId,
        p_environment: environment,
        p_original_transaction_id: current.originalTransactionId.trim(),
      });
      if (!owner.error && typeof owner.data === "string" && owner.data !== userId) {
        ({ data: applied, error } = await apply(owner.data));
      }
    }
    if (error) {
      if (error.code === "23503" || error.code === "22P02") {
        console.warn("webhook names an account that does not exist");
        return json({ ok: true, ignored: "unknown account" });
      }
      console.error("webhook entitlement apply failed", error.code ?? "unknown");
      return json({ error: "entitlement apply failed" }, 500);
    }
    if (applied === "notification_conflict") {
      console.warn("billing_event category=invalid_event reason=notification_uuid_conflict");
      return json({ error: "Invalid notification" }, 400);
    }
    if (applied === "unknown_ownership") {
      console.warn("billing_event category=unknown_ownership");
      return json({ ok: true, ignored: "ownership not established" });
    }
    if (applied === "ownership_conflict") {
      console.warn("billing_event category=ownership_conflict");
      return json({ ok: true, ignored: "ownership conflict" });
    }
    if (applied === "duplicate") {
      console.log("billing_event category=duplicate_event");
      return json({ ok: true, tier: ent?.tier ?? "free" });
    }
    if (applied === "stale_event") {
      console.log("billing_event category=stale_event_ignored");
      return json({ ok: true, ignored: "stale event" });
    }
    if (applied === "sandbox_over_production_blocked") {
      return json({ ok: true, ignored: "sandbox cannot change production entitlement" });
    }
    if (applied !== "applied") {
      console.error("webhook entitlement apply returned unexpected state");
      return json({ error: "entitlement apply failed" }, 500);
    }

    const safeLabel = (v: string | undefined) =>
      v && /^[A-Z][A-Z_]{0,63}$/.test(v) ? v : "-";
    console.log(
      "billing_event category=applied",
      safeLabel(payload.notificationType),
      safeLabel(payload.subtype),
      ent?.tier ?? "free",
      "status",
      status ?? "-",
    );
    return json({ ok: true, tier: ent?.tier ?? "free" });
  } catch (e) {
    /* Apple could not be reached or could not answer. Nothing has been written,
       and 503 is the one honest reply: it is not this notification's fault, and
       a resend is exactly what should happen. */
    if (e instanceof AppleJwsVerificationError) {
      // Forged/wrong-identity payloads mutate nothing. Retryable revocation
      // failures ask Apple to resend (503); permanent rejections answer 400
      // (Apple retries 40x, so a fixed config can still recover).
      console.warn("billing_event category=invalid_event reason=jws_verification");
      return e.retryable
        ? json({ error: "Verification unavailable; retry notification" }, 503)
        : json({ error: "Invalid notification" }, 400);
    }
    if (e instanceof AppleConfigurationError) {
      console.error("store-webhook configuration error");
      return json({ error: "Store not configured" }, 500);
    }
    if (e instanceof AppleUnavailableError) {
      console.error("store-webhook:", e.message);
      return json({ error: "Store unavailable" }, 503);
    }
    /* Apple answered 200 with an unusable body (malformed JSON, missing
       signed payload, no matching subscription entry): indeterminate, so
       nothing was written and Apple must resend rather than the event
       being acknowledged as "not found" or decided from a stale period. */
    if (e instanceof AppleIndeterminateError) {
      console.warn("billing_event category=indeterminate_apple_response");
      return json({ error: "Subscription state unavailable; retry notification" }, 503);
    }
    /* The detail goes to the log, not to the caller. Anyone on the internet can
       reach this handler, and `Apple credentials not configured` — which is
       what it answered with the private key missing — tells a stranger the
       state of this project's App Store setup for the price of one POST. */
    console.error("billing_event category=transient_failure", e instanceof Error ? e.name : "unknown");
    return json({ error: "Internal error" }, 500);
  }
});
