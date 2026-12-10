/**
 * Asking Apple what somebody actually bought.
 *
 * ── the design decision this file is built around ──
 *
 * Nothing the client sends and nothing the webhook sends is trusted before
 * cryptographic verification (Phase B4-02). The webhook's outer and nested
 * JWS are verified in `_shared/apple_jws.ts` with Apple's official library
 * against Apple Root CA G3, and the signed transaction/renewal data this
 * file fetches from the App Store Server API is verified the same way
 * before any claim is read. The answer still comes from a fresh HTTPS call
 * to Apple — a verified notification is a signal, not the state — so the
 * trust boundary is JWS verification plus TLS to
 * `api.storekit.itunes.apple.com` plus the `appAccountToken` check below.
 *
 * ── appAccountToken is what ties a purchase to a person ──
 *
 * The client tells us a transaction id, and a transaction id is not a secret —
 * anybody could send somebody else's. What makes it safe is that the app sets
 * `appAccountToken` to the buyer's own user id at purchase time, Apple stores
 * it with the transaction, and this server refuses any transaction whose token
 * does not match the caller. Without that check, a stolen transaction id is a
 * free subscription for whoever finds one.
 *
 * ── deprecated on purpose ──
 *
 * `verifyReceipt` is not used. Apple has marked it and Server Notifications v1
 * for deprecation in favour of the App Store Server API and notifications v2,
 * which return structured, Apple-signed transaction data instead of an
 * encrypted blob to parse.
 */

import {
  AppleConfigurationError,
  type AppleEnv,
  appleJwsVerifier,
} from "./apple_jws.ts";
import { readStreamCapped } from "./caps.ts";

export { AppleConfigurationError, type AppleEnv };

/** Apple's production and sandbox hosts. A build is one or the other, never both at once. */
const HOSTS = {
  production: "https://api.storekit.itunes.apple.com",
  sandbox: "https://api.storekit-sandbox.itunes.apple.com",
} as const;


/**
 * Apple could not answer — as opposed to Apple answering "no such transaction".
 *
 * ── the two were the same value, and that cost a paying customer ──
 *
 * Both lookups below returned `null` for a 404 *and* for a 500, a 429 or a 503.
 * The callers read `null` as a fact about the purchase, and the two facts they
 * inferred were both wrong:
 *
 *   · the webhook answered `200 {"ignored":"not found"}` to a transient Apple
 *     failure. 2xx is how Apple is told a notification was delivered, so it
 *     stops resending — the renewal or the refund is gone for good. Measured:
 *
 *         Apple /transactions → 500   200  {"ok":true,"ignored":"not found"}
 *         Apple /transactions → 429   200  {"ok":true,"ignored":"not found"}
 *
 *   · `resolveEntitlementTransaction` fell back to the transaction the *event*
 *     named, which is the exact stale-period bug the subscription lookup exists
 *     to prevent. One 429 and a late notification downgrades an active
 *     subscriber. Measured, against a subscription Apple says is active:
 *
 *         late EXPIRED for period 1, healthy       200  max/future
 *         late EXPIRED for period 1, /subs 500     200  free/null   ← đây
 *         late EXPIRED for period 1, /subs 429     200  free/null
 *
 * A separate type so neither can be reached by accident: 404 still means "no
 * such thing", and anything else stops the request instead of answering it.
 */
export class AppleUnavailableError extends Error {
  constructor(where: string, status: number | string) {
    super(`App Store Server API ${where} answered ${status}`);
    this.name = "AppleUnavailableError";
  }
}

/**
 * Apple answered 200 but the body cannot be trusted as an entitlement fact:
 * malformed JSON, a missing signed payload, or a subscription response with
 * no entry for the chain that was asked about. That is indeterminate, not
 * "not found" and not a licence to fall back to an older transaction —
 * handlers answer 503 and write nothing, so the observation is retried.
 *
 * Apple trả 200 nhưng thân phản hồi không dùng làm bằng chứng entitlement
 * được (JSON hỏng, thiếu signed payload, không có entry khớp chain): handler
 * trả 503, không ghi gì, để quan sát được thử lại.
 */
export class AppleIndeterminateError extends Error {
  constructor(where: string, reason: string) {
    super(`App Store Server API ${where} indeterminate: ${reason}`);
    this.name = "AppleIndeterminateError";
  }
}

/**
 * The one Apple environment this backend is allowed to accept.
 *
 * Sandbox and Production are separate trust domains. A backend must declare
 * exactly one in APPLE_ENV; missing, unknown, or mixed configuration fails
 * closed instead of silently choosing a world or accepting both.
 *
 * Sandbox và Production là hai miền tin cậy riêng. Backend phải khai đúng
 * một môi trường; thiếu, lạ, hoặc trộn cả hai đều bị từ chối.
 */
export function appleEnvironmentFrom(raw: string | undefined): AppleEnv | null {
  const value = raw?.trim().toLowerCase();
  return value === "production" || value === "sandbox" ? value : null;
}

export function appleEnvironment(): AppleEnv {
  const env = appleEnvironmentFrom(Deno.env.get("APPLE_ENV"));
  if (!env) throw new AppleConfigurationError("APPLE_ENV must be exactly production or sandbox");
  return env;
}

export function configuredBundleId(): string {
  const bundleId = Deno.env.get("APPLE_BUNDLE_ID")?.trim();
  if (!bundleId) throw new AppleConfigurationError("APPLE_BUNDLE_ID not configured");
  // Trimmed ends are a paste artefact; whitespace inside (or an absurd
  // length) is a mis-typed secret, classified as configuration — handlers
  // answer "Store not configured", never an entitlement decision.
  if (/\s/.test(bundleId) || bundleId.length > 255) {
    throw new AppleConfigurationError("APPLE_BUNDLE_ID is malformed");
  }
  return bundleId;
}

/**
 * One trimmed Apple credential/config value, or a configuration error.
 * Blank-after-trim and embedded whitespace are mis-typed secrets; they must
 * classify as AppleConfigurationError, not surface as a generic 500 or be
 * sent to Apple as a malformed JWT claim.
 */
export function trimmedAppleConfig(
  name: string,
  raw: string | undefined,
): string {
  const value = raw?.trim();
  if (!value) throw new AppleConfigurationError(`${name} not configured`);
  if (/\s/.test(value)) {
    throw new AppleConfigurationError(`${name} is malformed`);
  }
  return value;
}

export interface AppleTransaction {
  transactionId: string;
  originalTransactionId: string;
  productId: string;
  bundleId?: string;
  /** the user id the app attached at purchase time */
  appAccountToken?: string;
  /** ms since epoch; absent for non-renewing products */
  expiresDate?: number;
  revocationDate?: number;
  /** ms since epoch; when Apple signed this JWS data (observation time) */
  signedDate?: number;
  purchaseDate?: number;
  environment?: string;
  /**
   * Apple's own word for what kind of product this is — `"Auto-Renewable
   * Subscription"`, `"Non-Consumable"`, `"Consumable"`, `"Non-Renewing
   * Subscription"`.
   *
   * Modelled because it is the only thing that can tell a *lifetime purchase*
   * from a *subscription whose expiry did not arrive*, and those two produce
   * the same shape here: no `expiresDate`. Read `entitlementFrom` for what is
   * done with the distinction.
   */
  type?: string;
}

/** One entry of Apple's Get All Subscription Statuses response. */
interface SubscriptionStatus {
  originalTransactionId?: string;
  /** 1 active · 2 expired · 3 billing retry · 4 grace period · 5 revoked */
  status?: number;
  signedTransactionInfo?: string;
  signedRenewalInfo?: string;
}

/** Renewal metadata returned alongside Apple's latest subscription transaction. */
export interface AppleRenewalInfo {
  /** Unix epoch milliseconds; access may continue through this date in status 4. */
  gracePeriodExpiresDate?: number;
  /** ms since epoch; when Apple signed this renewal-info JWS */
  signedDate?: number;
  /** 0 means the customer turned off renewal; it does not end current paid access. */
  autoRenewStatus?: number;
  isInBillingRetryPeriod?: boolean;
}

/* `Uint8Array<ArrayBuffer>`, not bare `Uint8Array`: Web Crypto's
   `BufferSource` requires an `ArrayBuffer`-backed view, and the bare
   type widens to `ArrayBufferLike` (which admits `SharedArrayBuffer`),
   so `importKey` below would not type-check. The bytes were always
   `ArrayBuffer`-backed — `new Uint8Array(n)` allocates one — so this
   annotation changes no runtime behavior. */
function b64urlToBytes(s: string): Uint8Array<ArrayBuffer> {
  const b64 = s.replace(/-/g, "+").replace(/_/g, "/").padEnd(Math.ceil(s.length / 4) * 4, "=");
  const bin = atob(b64);
  const out: Uint8Array<ArrayBuffer> = new Uint8Array(bin.length);
  for (let i = 0; i < bin.length; i++) out[i] = bin.charCodeAt(i);
  return out;
}

function bytesToB64url(b: Uint8Array): string {
  let s = "";
  for (const x of b) s += String.fromCharCode(x);
  return btoa(s).replace(/\+/g, "-").replace(/\//g, "_").replace(/=+$/, "");
}

/**
 * The bearer token Apple's API wants: ES256, signed with the App Store Connect
 * key, valid for a few minutes.
 *
 * `bid` is the bundle id and Apple rejects the token without it. The private
 * key is a PKCS#8 `.p8` from App Store Connect, stored as a secret — it is the
 * one credential here that would let somebody else read this app's sales data,
 * so it never travels to a client.
 */
async function appleJwt(): Promise<string> {
  const keyId = trimmedAppleConfig("APPLE_KEY_ID", Deno.env.get("APPLE_KEY_ID"));
  const issuerId = trimmedAppleConfig(
    "APPLE_ISSUER_ID",
    Deno.env.get("APPLE_ISSUER_ID"),
  );
  const bundleId = configuredBundleId();
  const p8 = Deno.env.get("APPLE_PRIVATE_KEY")?.trim();
  if (!p8) throw new AppleConfigurationError("APPLE_PRIVATE_KEY not configured");

  const pem = p8.replace(/-----[^-]+-----/g, "").replace(/\s+/g, "");
  let key: CryptoKey;
  try {
    key = await crypto.subtle.importKey(
      "pkcs8",
      b64urlToBytes(pem.replace(/\+/g, "-").replace(/\//g, "_")),
      { name: "ECDSA", namedCurve: "P-256" },
      false,
      ["sign"],
    );
  } catch {
    throw new AppleConfigurationError("APPLE_PRIVATE_KEY is malformed");
  }

  const now = Math.floor(Date.now() / 1000);
  const header = { alg: "ES256", kid: keyId, typ: "JWT" };
  const claims = {
    iss: issuerId,
    iat: now,
    exp: now + 300,
    aud: "appstoreconnect-v1",
    bid: bundleId,
  };
  const enc = new TextEncoder();
  const signingInput =
    bytesToB64url(enc.encode(JSON.stringify(header))) +
    "." +
    bytesToB64url(enc.encode(JSON.stringify(claims)));

  /* Web Crypto's ECDSA output is raw r‖s, which is exactly the 64 bytes JWS
     ES256 wants — no DER unwrapping, which is the step people get wrong. */
  const sig = new Uint8Array(
    await crypto.subtle.sign({ name: "ECDSA", hash: "SHA-256" }, key, enc.encode(signingInput)),
  );
  return `${signingInput}.${bytesToB64url(sig)}`;
}

/**
 * The JSON body of an App Store Server API response, or `null` for 404 only.
 *
 * 404 is the one answer that means "no such thing". A non-2xx host could not
 * answer (unavailable), and a 200 whose body is not JSON answered something
 * unusable (indeterminate); neither may be read as `null`, because callers
 * treat `null` as a fact about the purchase.
 */
/** Whole-call ceiling for one App Store Server API request (headers+body). */
export const APPLE_FETCH_TIMEOUT_MS = 15_000;
/** Signed payloads are a few KiB; 1 MiB bounds a hostile/broken response. */
export const APPLE_RESPONSE_MAX_BYTES = 1024 * 1024;

export async function appleResponseJson(
  res: Response,
  where: string,
  opts: { maxBytes?: number; timeoutMs?: number } = {},
): Promise<unknown | null> {
  if (res.status === 404) {
    await res.body?.cancel().catch(() => {});
    return null;
  }
  if (!res.ok) {
    // Includes 3xx: redirects are never followed with the bearer JWT
    // (fetch is called with redirect: "manual"), and a redirect is not an
    // entitlement answer — unavailable, so handlers retry and write nothing.
    console.error("App Store Server API", where, res.status);
    await res.body?.cancel().catch(() => {});
    throw new AppleUnavailableError(where, res.status);
  }
  const maxBytes = opts.maxBytes ?? APPLE_RESPONSE_MAX_BYTES;
  const declared = Number(res.headers?.get?.("content-length"));
  if (Number.isFinite(declared) && declared > maxBytes) {
    await res.body?.cancel().catch(() => {});
    throw new AppleIndeterminateError(where, "response too large");
  }
  const stream = (res as { body?: ReadableStream<Uint8Array> | null }).body;
  if (!stream || typeof stream.getReader !== "function") {
    // Plain-object harness response: already in memory, still capped.
    try {
      const value: unknown = await res.json();
      if (JSON.stringify(value)?.length > maxBytes) {
        throw new AppleIndeterminateError(where, "response too large");
      }
      return value;
    } catch (e) {
      if (e instanceof AppleIndeterminateError) throw e;
      throw new AppleIndeterminateError(where, "malformed JSON body");
    }
  }
  const read = await readStreamCapped(
    stream,
    maxBytes,
    opts.timeoutMs ?? APPLE_FETCH_TIMEOUT_MS,
  );
  if (!read.ok) {
    if (read.reason === "too_large") {
      throw new AppleIndeterminateError(where, "response too large");
    }
    // Timeout / broken stream mid-body: Apple did not finish answering.
    throw new AppleUnavailableError(where, read.reason);
  }
  try {
    return JSON.parse(new TextDecoder().decode(read.bytes));
  } catch {
    throw new AppleIndeterminateError(where, "malformed JSON body");
  }
}

/**
 * One bounded App Store Server API GET: timeout over headers and body,
 * redirects refused (never re-send the bearer JWT to a redirect target),
 * response size capped, and every transport failure classified as
 * AppleUnavailableError so handlers answer 503 and write nothing.
 */
export async function appleFetchJson(
  url: string,
  jwt: string,
  where: string,
  opts: {
    fetchFn?: typeof fetch;
    timeoutMs?: number;
    maxBytes?: number;
  } = {},
): Promise<unknown | null> {
  const timeoutMs = opts.timeoutMs ?? APPLE_FETCH_TIMEOUT_MS;
  const ctrl = new AbortController();
  const timer = setTimeout(() => ctrl.abort(), timeoutMs);
  try {
    const res = await (opts.fetchFn ?? fetch)(url, {
      headers: { Authorization: `Bearer ${jwt}` },
      redirect: "manual",
      signal: ctrl.signal,
    });
    return await appleResponseJson(res, where, {
      maxBytes: opts.maxBytes,
      timeoutMs,
    });
  } catch (e) {
    if (
      e instanceof AppleUnavailableError ||
      e instanceof AppleIndeterminateError ||
      e instanceof AppleConfigurationError
    ) throw e;
    // Network failure, DNS/TLS, or our own timeout abort.
    throw new AppleUnavailableError(
      where,
      ctrl.signal.aborted ? "timeout" : "unreachable",
    );
  } finally {
    clearTimeout(timer);
  }
}

function isRecord(value: unknown): value is Record<string, unknown> {
  return typeof value === "object" && value !== null && !Array.isArray(value);
}

/**
 * The signed transaction payload inside a 200 body. Missing, blank, or
 * non-string is indeterminate: the transaction was asked about and Apple
 * claimed to answer, so this is not the 404 "no such transaction" fact.
 */
export function signedTransactionFromAppleBody(body: unknown, where: string): string {
  const signed = isRecord(body) ? body.signedTransactionInfo : undefined;
  if (typeof signed !== "string" || signed.trim() === "") {
    throw new AppleIndeterminateError(where, "missing signedTransactionInfo");
  }
  return signed;
}

/**
 * The subscription-status entry for exactly the chain that was asked about.
 *
 * A 200 with no matching entry, a structurally malformed body, or a matching
 * entry without its signed transaction is indeterminate. Returning `null`
 * here would make the caller fall back to the (possibly stale) transaction
 * the event named; only the endpoint's 404 may mean "not a subscription".
 */
export function subscriptionEntryFromAppleBody(
  body: unknown,
  originalTransactionId: string,
  where: string,
): SubscriptionStatus {
  if (!isRecord(body) || !Array.isArray(body.data)) {
    throw new AppleIndeterminateError(where, "malformed subscription status body");
  }
  for (const group of body.data) {
    if (
      !isRecord(group) ||
      (group.lastTransactions !== undefined && !Array.isArray(group.lastTransactions))
    ) {
      throw new AppleIndeterminateError(where, "malformed subscription group");
    }
    for (const entry of group.lastTransactions ?? []) {
      if (!isRecord(entry)) {
        throw new AppleIndeterminateError(where, "malformed subscription entry");
      }
      if (entry.originalTransactionId !== originalTransactionId) continue;
      const signed = entry.signedTransactionInfo;
      if (typeof signed !== "string" || signed.trim() === "") {
        throw new AppleIndeterminateError(where, "matching entry missing signedTransactionInfo");
      }
      const renewal = entry.signedRenewalInfo;
      if (renewal !== undefined && (typeof renewal !== "string" || renewal.trim() === "")) {
        throw new AppleIndeterminateError(where, "matching entry malformed signedRenewalInfo");
      }
      return entry as SubscriptionStatus;
    }
  }
  throw new AppleIndeterminateError(where, "no subscription entry for original transaction");
}

/**
 * Everything Apple knows about one transaction, fetched over TLS.
 *
 * Only the one environment this backend declared is consulted. `null` means
 * that host said 404; a host that could not answer, or answered a malformed
 * 200, throws instead.
 */
export async function fetchTransaction(transactionId: string): Promise<AppleTransaction | null> {
  const env = appleEnvironment();
  const jwt = await appleJwt();
  const body = await appleFetchJson(
    `${HOSTS[env]}/inApps/v1/transactions/${encodeURIComponent(transactionId)}`,
    jwt,
    `transactions/${env}`,
  );
  if (body === null) return null;
  const signed = signedTransactionFromAppleBody(body, `transactions/${env}`);
  // B4-02: verified (chain, bundle, environment) before any claim is read.
  const tx = await appleJwsVerifier(env, configuredBundleId())
    .verifyTransaction<AppleTransaction>(signed);
  return { ...tx, environment: env };
}

/**
 * The subscription's state **now**, rather than one period's.
 *
 * ── the bug this exists for ──
 *
 * `fetchTransaction` answers "what is the state of *this transaction*". For an
 * auto-renewable subscription that is the wrong question, and the difference is
 * a paying customer losing access.
 *
 * Every renewal mints a **new** `transactionId`; only `originalTransactionId`
 * names the subscription across its whole life. Apple retries a notification
 * for days, so one about period 1 can easily land after period 2 has started —
 * and looking up period 1 returns period 1: `expiresDate` in the past,
 * `entitlementFrom` returns null, and the handler writes `free` over an active
 * subscription. Measured against the real handlers:
 *
 *     1. webhook DID_RENEW cho kỳ 2        200  max exp=tương lai
 *     4. webhook CŨ của kỳ 1 tới muộn      200  free exp=null      ← đây
 *
 * Nothing re-checks afterwards, so the customer stays downgraded until the next
 * Apple event — up to a month — or until they think to press restore.
 *
 * ── Get All Subscription Statuses ──
 *
 * `/inApps/v1/subscriptions/{originalTransactionId}` returns the *latest*
 * transaction for each subscription in the group, whatever triggered the
 * lookup. That is the state this server should be writing down, and asking for
 * it makes the ordering of notifications stop mattering: every event, early,
 * late or duplicated, resolves to the same current answer.
 *
 * The status is part of the entitlement decision, not merely a log field:
 * active and cancelled-but-active subscriptions retain access through the
 * transaction expiry; billing retry does not extend paid access by itself;
 * grace period retains access through Apple's gracePeriodExpiresDate; expired
 * and revoked states do not grant access.
 *
 * Returns `null` when the product is not a subscription at all (a lifetime
 * purchase has no subscription status), and the caller falls back to the
 * transaction it already has.
 */
export async function fetchSubscriptionState(
  originalTransactionId: string,
  env: AppleEnv,
): Promise<{ tx: AppleTransaction; status?: number; renewalInfo?: AppleRenewalInfo } | null> {
  const jwt = await appleJwt();
  /* 404 is an answer: this product has no subscription status, so it is not a
     subscription, and the caller falls back to the transaction it already has.
     Anything else is not an answer — falling back on it writes down a period
     Apple never said was current. A malformed 200 (bad JSON, no entry for
     this chain, missing signed payload) is indeterminate, never that
     fallback. */
  const body = await appleFetchJson(
    `${HOSTS[env]}/inApps/v1/subscriptions/${encodeURIComponent(originalTransactionId)}`,
    jwt,
    `subscriptions/${env}`,
  );
  if (body === null) return null;
  const entry = subscriptionEntryFromAppleBody(body, originalTransactionId, `subscriptions/${env}`);
  const verifier = appleJwsVerifier(env, configuredBundleId());
  const tx = await verifier.verifyTransaction<AppleTransaction>(entry.signedTransactionInfo!);
  const renewalInfo = entry.signedRenewalInfo
    ? await verifier.verifyRenewalInfo<AppleRenewalInfo>(entry.signedRenewalInfo)
    : undefined;
  return { tx: { ...tx, environment: env }, status: entry.status, renewalInfo };
}

/**
 * The transaction an entitlement should be decided from, given any transaction
 * id from any event.
 *
 * Two answers come back, and they are different on purpose:
 *
 *   · `identity` is the transaction that was actually asked about. Its
 *     `appAccountToken` is what proves whose purchase this is, and it is the
 *     one the caller compares against the signed-in user.
 *   · `current` is the subscription's latest state, which is what gets written
 *     down.
 *
 * For a lifetime purchase the two are the same object.
 */
export async function resolveEntitlementTransaction(
  transactionId: string,
): Promise<{
  identity: AppleTransaction;
  current: AppleTransaction;
  status?: number;
  renewalInfo?: AppleRenewalInfo;
} | null> {
  const identity = await fetchTransaction(transactionId);
  if (!identity) return null;
  const env = appleEnvironment();
  const latest = identity.originalTransactionId
    ? await fetchSubscriptionState(identity.originalTransactionId, env)
    : null;
  return {
    identity,
    current: latest?.tx ?? identity,
    status: latest?.status,
    renewalInfo: latest?.renewalInfo,
  };
}

export type AppleChainValidation =
  | "valid"
  | "invalid_transaction"
  | "bundle_mismatch"
  | "environment_mismatch";

/** Validate the Apple-returned chain identity before any ownership mutation. */
export function validateAppleTransactionChain(
  identity: AppleTransaction,
  current: AppleTransaction,
  expectedBundleId: string,
  expectedEnvironment: AppleEnv,
): AppleChainValidation {
  const nonBlank = (value: unknown): value is string =>
    typeof value === "string" && value.trim().length > 0 && value.trim().length <= 128;
  if (
    !nonBlank(identity.transactionId) || !nonBlank(current.transactionId) ||
    !nonBlank(identity.originalTransactionId) || !nonBlank(current.originalTransactionId) ||
    identity.originalTransactionId.trim() !== current.originalTransactionId.trim() ||
    !nonBlank(identity.productId) || !nonBlank(current.productId)
  ) return "invalid_transaction";
  if (identity.bundleId?.trim() !== expectedBundleId || current.bundleId?.trim() !== expectedBundleId) {
    return "bundle_mismatch";
  }
  if (identity.environment !== expectedEnvironment || current.environment !== expectedEnvironment) {
    return "environment_mismatch";
  }
  return "valid";
}

/**
 * Which product ids map to which tier. The only place that mapping exists.
 *
 * Incomplete or ambiguous configuration and an unmapped product are explicit
 * errors, never evidence that a subscriber should be downgraded. Both Plus
 * and Max ids must be present, non-blank, and distinct before either product
 * can be trusted; otherwise a partial deployment could silently turn a paid
 * entitlement into `free` when Apple sends the next event.
 *
 * Cấu hình thiếu/trùng và product chưa ánh xạ đều là lỗi rõ ràng, không phải
 * bằng chứng để hạ gói. Cả hai product id phải có mặt, không trống và khác
 * nhau trước khi bất kỳ product nào được tin cậy.
 */
export type ProductTier = "plus" | "max" | "unconfigured" | "unknown_product";

export function tierForProductConfig(
  productId: string,
  plusProductId: string | undefined,
  maxProductId: string | undefined,
): ProductTier {
  const plus = plusProductId?.trim();
  const max = maxProductId?.trim();
  if (!plus || !max || plus === max || /\s/.test(plus) || /\s/.test(max)) {
    return "unconfigured";
  }
  if (productId === max) return "max";
  if (productId === plus) return "plus";
  return "unknown_product";
}

export function tierFor(productId: string): ProductTier {
  return tierForProductConfig(
    productId,
    Deno.env.get("PRODUCT_ID_PLUS"),
    Deno.env.get("PRODUCT_ID_MAX"),
  );
}

/**
 * Whether this transaction entitles anybody to anything right now.
 *
 * Revocation is checked before expiry because a refunded subscription can still
 * have a future `expiresDate` — Apple records that the customer got their money
 * back without rewriting when the period would have ended. Reading expiry first
 * keeps a refunded user subscribed until the date they no longer paid for.
 */
export type EntitlementDecision =
  | { tier: "plus" | "max"; expiresAt: string | null }
  | null
  | "unconfigured"
  | "unknown_product"
  | "indeterminate";

/**
 * Whether an Apple millisecond date can be acted on at all.
 *
 * Signed payloads are verified, but a verified payload can still carry a
 * date this backend must not write down: NaN/Infinity (which the old
 * truthiness checks read as "absent" or crashed `toISOString()`), a
 * pre-2020 value (the RPC's own chronology floor; this app sold nothing
 * then), or an expiry absurdly far ahead, which is a lifetime grant by
 * another name. Any of those is indeterminate — preserve the prior
 * entitlement and retry — never a grant and never a downgrade to free.
 * Expiry may legitimately sit years ahead (annual plan plus grace), so its
 * ceiling is generous; event dates (revocation, purchase, signed) may only
 * sit within clock skew ahead of now.
 */
const APPLE_DATE_MIN_MS = Date.UTC(2020, 0, 1);
const APPLE_EXPIRY_MAX_AHEAD_MS = 5 * 366 * 86_400_000;
const APPLE_EVENT_MAX_AHEAD_MS = 86_400_000;

function isReasonableAppleDate(
  value: unknown,
  now: number,
  maxAheadMs: number,
): value is number {
  return typeof value === "number" && Number.isFinite(value) &&
    value >= APPLE_DATE_MIN_MS && value <= now + maxAheadMs;
}

export function entitlementFromProductConfig(
  tx: AppleTransaction,
  plusProductId: string | undefined,
  maxProductId: string | undefined,
  now = Date.now(),
): EntitlementDecision {
  /* Product identity is checked before revocation/expiry: an unmapped or
     incompletely configured product must not modify an existing entitlement,
     even if this particular transaction is revoked or expired. */
  const tier = tierForProductConfig(tx.productId, plusProductId, maxProductId);
  if (tier === "unconfigured" || tier === "unknown_product") return tier;
  if (
    tx.purchaseDate !== undefined &&
    !isReasonableAppleDate(tx.purchaseDate, now, APPLE_EVENT_MAX_AHEAD_MS)
  ) return "indeterminate";
  if (tx.revocationDate !== undefined) {
    if (!isReasonableAppleDate(tx.revocationDate, now, APPLE_EVENT_MAX_AHEAD_MS)) {
      return "indeterminate";
    }
    return null;
  }
  if (tx.expiresDate !== undefined) {
    if (!isReasonableAppleDate(tx.expiresDate, now, APPLE_EXPIRY_MAX_AHEAD_MS)) {
      return "indeterminate";
    }
    if (tx.expiresDate <= now) return null;
  }
  /*
    ── a subscription with no expiry is not a lifetime membership ──

    `expiresAt: null` means *forever* to `current_tier()`, which reads
    `expires_at IS NULL OR expires_at > now()`. That is correct for a
    non-consumable somebody bought outright, and it is the worst possible
    reading of an auto-renewable subscription whose `expiresDate` did not come
    back — one malformed response and the account is `max` for ever, with
    nothing in the app able to notice.

    Apple's own `type` is what separates the two, so the impossible state is
    refused rather than resolved in the customer's favour: the next
    notification, or a restore, writes the real answer.
  */
  if (!tx.expiresDate && tx.type !== "Non-Consumable") {
    console.error("transaction without expiresDate and explicit lifetime type — refusing to grant forever");
    return "indeterminate";
  }
  return {
    tier,
    expiresAt: tx.expiresDate ? new Date(tx.expiresDate).toISOString() : null,
  };
}

/**
 * Apply Apple's subscription status to the paid-through transaction.
 *
 * Status 3 (billing retry) does not create extra paid time: access continues
 * only until the already-paid transaction expiry unless Apple moves the
 * subscription into status 4 (grace period). Status 4 uses Apple's explicit
 * gracePeriodExpiresDate. Status 1 remains entitled until expiry even when
 * autoRenewStatus is 0 (cancelled but still active).
 *
 * An incomplete or unknown status is indeterminate, not evidence of expiry.
 * Callers must leave the last verified entitlement untouched and retry rather
 * than writing "free" from incomplete Apple data.
 */
export function entitlementFromSubscriptionState(
  tx: AppleTransaction,
  status: number | undefined,
  renewalInfo: AppleRenewalInfo | undefined,
  plusProductId: string | undefined,
  maxProductId: string | undefined,
  now = Date.now(),
): EntitlementDecision {
  const tier = tierForProductConfig(tx.productId, plusProductId, maxProductId);
  if (tier === "unconfigured" || tier === "unknown_product") return tier;

  /* Malformed dates are indeterminate before any status shortcut: a NaN
     revocationDate must not read as "revoked" (free) or as "absent"
     (grant), and an unreasonable expiry must not be written down. */
  if (
    (tx.purchaseDate !== undefined &&
      !isReasonableAppleDate(tx.purchaseDate, now, APPLE_EVENT_MAX_AHEAD_MS)) ||
    (tx.revocationDate !== undefined &&
      !isReasonableAppleDate(tx.revocationDate, now, APPLE_EVENT_MAX_AHEAD_MS)) ||
    (tx.expiresDate !== undefined &&
      !isReasonableAppleDate(tx.expiresDate, now, APPLE_EXPIRY_MAX_AHEAD_MS))
  ) return "indeterminate";

  if (tx.revocationDate !== undefined || status === 5) return null;
  if (status !== undefined && (!Number.isInteger(status) || ![1, 2, 3, 4, 5].includes(status))) {
    return "indeterminate";
  }
  if (status === 2) return null;

  if (status === 4) {
    const graceExpiry = renewalInfo?.gracePeriodExpiresDate;
    if (
      tx.expiresDate === undefined ||
      !isReasonableAppleDate(graceExpiry, now, APPLE_EXPIRY_MAX_AHEAD_MS)
    ) {
      return "indeterminate";
    }
    const effectiveExpiry = Math.max(tx.expiresDate, graceExpiry);
    if (effectiveExpiry <= now) return null;
    return entitlementFromProductConfig(
      { ...tx, expiresDate: effectiveExpiry },
      plusProductId,
      maxProductId,
      now,
    );
  }

  // Auto-renewable products must have a recognized Apple status. Falling back
  // to the event's older transaction could otherwise erase a current renewal.
  if (status === undefined && tx.type === "Auto-Renewable Subscription") {
    return "indeterminate";
  }

  // For status 1 this also preserves cancelled-but-active subscriptions.
  // For status 3, the existing transaction expiry is the paid-through limit;
  // billing retry alone is not an entitlement extension.
  return entitlementFromProductConfig(tx, plusProductId, maxProductId, now);
}

/** Client-facing lifecycle name for an Apple subscription status (Phase C).
 * The client must never report expired/revoked/billing-retry as a completed
 * purchase; grace period keeps paid access only through Apple's grace expiry. */
export function subscriptionLifecycle(
  status: number | undefined,
  tx: AppleTransaction,
): "active" | "grace_period" | "billing_retry" | "expired" | "revoked" | "inactive" {
  if (
    (typeof tx.revocationDate === "number" && Number.isFinite(tx.revocationDate) &&
      tx.revocationDate > 0) || status === 5
  ) return "revoked";
  switch (status) {
    case 1: return "active";
    case 2: return "expired";
    case 3: return "billing_retry";
    case 4: return "grace_period";
    default: return "inactive";
  }
}

export function entitlementFrom(
  tx: AppleTransaction,
  status?: number,
  renewalInfo?: AppleRenewalInfo,
): EntitlementDecision {
  return entitlementFromSubscriptionState(
    tx,
    status,
    renewalInfo,
    Deno.env.get("PRODUCT_ID_PLUS"),
    Deno.env.get("PRODUCT_ID_MAX"),
  );
}

/**
 * Authoritative chronology for one Apple state observation (Phase B4).
 *
 * Both handlers re-ask Apple for the subscription's *current* state, which
 * makes notification arrival order irrelevant — but two handlers can still
 * fetch at different times and race to write, so a stale observation must
 * not overwrite a newer one. `signedDate` is when Apple signed the JWS data
 * returned over TLS: an observation timestamp from Apple itself, not local
 * arrival time. Missing or implausible chronology returns null and callers
 * fail closed (preserve prior entitlement, retry) rather than grant or
 * downgrade on unorderable data.
 *
 * Mốc thời gian quan sát do Apple ký (signedDate), không phải giờ webhook
 * tới. Thiếu hoặc vô lý thì trả null để handler giữ nguyên entitlement cũ
 * và retry, không cấp/hạ gói trên dữ liệu không xếp thứ tự được.
 */
export function appleStateChronology(
  current: AppleTransaction,
  renewalInfo?: AppleRenewalInfo,
  now = Date.now(),
): string | null {
  /* A present-but-malformed signedDate (non-finite, pre-2020, far future)
     poisons the whole observation rather than being silently dropped in
     favour of the other payload: partially trusted chronology could order
     this state against the watermark wrongly. A far-future watermark would
     poison the chain's ordering permanently. */
  const present = [current.signedDate, renewalInfo?.signedDate]
    .filter((v) => v !== undefined);
  if (present.length === 0) return null;
  if (!present.every((v) => isReasonableAppleDate(v, now, APPLE_EVENT_MAX_AHEAD_MS))) {
    return null;
  }
  const latest = Math.max(...(present as number[]));
  return new Date(latest).toISOString();
}
