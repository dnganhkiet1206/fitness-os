/**
 * Taking back a Sign in with Apple grant when its account is deleted.
 *
 * ── why this exists ──
 *
 * App Store Review Guideline 5.1.1(v) requires an app that offers Sign in
 * with Apple to call Apple's token revocation API when the account is
 * deleted. Deleting the Supabase user alone leaves Apple's grant standing:
 * Apple keeps issuing tokens for an account this project has forgotten.
 * `delete-account` calls this before it deletes anything, and a failure
 * here never blocks the deletion — losing the account is the thing the
 * person asked for, and revocation can be retried from the log.
 *
 * ── a different key from the App Store Server API ──
 *
 * `_shared/apple.ts` signs with an App Store Connect API key (Users and
 * Access → Keys). This flow needs a key with the Sign in with Apple
 * capability enabled (Certificates, Identifiers & Profiles → Keys) — a
 * different key, a different key id, a different JWT audience. Sharing one
 * credential across the two would silently fail against one of the two
 * APIs, so the four values below are separate secrets:
 *
 *   APPLE_SIGNIN_TEAM_ID      the 10-character Team ID
 *   APPLE_SIGNIN_KEY_ID       the Key ID of the Sign in with Apple key
 *   APPLE_SIGNIN_PRIVATE_KEY  the `.p8` contents, PEM with headers
 *   APPLE_SIGNIN_CLIENT_ID    the client id the grant was issued for —
 *                             the bundle id for the native flow
 *                             (`com.ascnd.fitnessos`), the Service ID for
 *                             the web OAuth flow
 *
 * Any of them missing means revocation is skipped, loudly, and deletion
 * proceeds. That is deliberate: the button is currently hidden in the
 * native app, so most deletions have no Apple grant at all, and a missing
 * secret must never turn into a failed deletion.
 *
 * ── where the token comes from ──
 *
 * Apple revokes a *refresh token* (or, failing that, an access token). The
 * server does not hold one: Supabase keeps the provider tokens from the
 * sign-in, and the admin API does not hand them back. So the client sends
 * `apple_authorization_code` in the delete-account body — a fresh code from
 * re-authenticating with Apple at deletion time — and the server exchanges
 * it for a refresh token and revokes that. Codes are single-use and expire
 * in minutes, so only a code minted for this deletion works.
 *
 * ── whose grant it is (Master Audit 28/11, SEC-13) ──
 *
 * The first version also accepted a raw `apple_refresh_token`, and checked
 * only that the account being deleted *has* an Apple identity — never that
 * the token belonged to it. Somebody holding another person's refresh token
 * could delete their own account and revoke the other person's grant. Both
 * halves are closed:
 *
 *   · the raw refresh-token field is gone (no client ever sent it);
 *   · the code exchange returns an `id_token` straight from Apple over TLS,
 *     and its `sub` must be one of the Apple identities of the account being
 *     deleted (`iss` and `aud` are checked too). No match, or no Apple
 *     subject known for the account, means no revocation — logged, and the
 *     deletion proceeds.
 *
 * Neither is sent by the client today: the client half (re-authenticate
 * with Apple inside the delete flow, send the code) is follow-up work,
 * recorded in CONSTRAINTS_AND_DEFERRED.md. Until it lands, deletions of
 * Apple-linked accounts log `no_token` and proceed — visible, not silent.
 *
 * ── what is never logged ──
 *
 * Tokens and codes are secrets. Logs carry only the outcome and Apple's
 * error code (`invalid_grant`, `invalid_client`, …), never token material,
 * never the client secret.
 */

import { readResponseJsonCapped } from "./caps.ts";

const TOKEN_URL = "https://appleid.apple.com/auth/token";
const REVOKE_URL = "https://appleid.apple.com/auth/revoke";

export interface AppleSignInConfig {
  teamId: string;
  keyId: string;
  /** PEM contents of the `.p8`, headers included. */
  privateKey: string;
  clientId: string;
}

/** The four secrets above, or `null` when any is missing. */
export function appleSignInConfig(): AppleSignInConfig | null {
  const teamId = Deno.env.get("APPLE_SIGNIN_TEAM_ID");
  const keyId = Deno.env.get("APPLE_SIGNIN_KEY_ID");
  const privateKey = Deno.env.get("APPLE_SIGNIN_PRIVATE_KEY");
  const clientId = Deno.env.get("APPLE_SIGNIN_CLIENT_ID");
  if (!teamId || !keyId || !privateKey || !clientId) return null;
  return { teamId, keyId, privateKey, clientId };
}

export type AppleRevokeOutcome =
  | { status: "revoked" }
  | { status: "not_configured" }
  | { status: "no_token" }
  | { status: "failed"; detail: string };

/** The JSON payload of a JWT, unverified, or `null` when it is not one. */
function jwtPayload(token: unknown): Record<string, unknown> | null {
  if (typeof token !== "string") return null;
  const part = token.split(".")[1];
  if (!part) return null;
  try {
    const b64 = part.replace(/-/g, "+").replace(/_/g, "/").padEnd(Math.ceil(part.length / 4) * 4, "=");
    const bin = atob(b64);
    const bytes = new Uint8Array(bin.length);
    for (let i = 0; i < bin.length; i++) bytes[i] = bin.charCodeAt(i);
    const parsed: unknown = JSON.parse(new TextDecoder().decode(bytes));
    return parsed && typeof parsed === "object" ? parsed as Record<string, unknown> : null;
  } catch {
    return null;
  }
}

/**
 * The Apple subject an `id_token` names, when it was issued by Apple for
 * this client; otherwise `null`.
 *
 * The signature is not checked, and does not need to be: this token is
 * read from the body of Apple's own token-endpoint response, fetched by
 * this function over TLS a moment ago — not from anything the caller sent.
 * `iss` / `aud` are checked anyway, so a response for some other client
 * can never pass for this one.
 */
function appleSubject(idToken: unknown, clientId: string): string | null {
  const claims = jwtPayload(idToken);
  if (!claims) return null;
  if (claims.iss !== "https://appleid.apple.com") return null;
  const aud = claims.aud;
  if (!(aud === clientId || (Array.isArray(aud) && aud.includes(clientId)))) return null;
  return typeof claims.sub === "string" && claims.sub ? claims.sub : null;
}

/* `Uint8Array<ArrayBuffer>`, not bare `Uint8Array`: Web Crypto's
   `BufferSource` requires an `ArrayBuffer`-backed view, and the bare
   type widens to `ArrayBufferLike` (which admits `SharedArrayBuffer`),
   so `importKey` below would not type-check. The bytes were always
   `ArrayBuffer`-backed — `new Uint8Array(n)` allocates one — so this
   annotation changes no runtime behavior. */
function b64ToBytes(s: string): Uint8Array<ArrayBuffer> {
  const bin = atob(s);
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
 * The `client_secret` Apple wants: ES256, signed with the Sign in with
 * Apple key, valid for a few minutes.
 *
 * The claims are the ones Apple's token endpoint requires — `iss` is the
 * Team ID, `aud` is `https://appleid.apple.com`, `sub` is the client id
 * the grant was issued for — and they are *not* the App Store Server API
 * claims in `_shared/apple.ts` (issuer id, `appstoreconnect-v1` audience,
 * bundle id). Same signing mechanics, different identity.
 */
async function signInClientSecret(cfg: AppleSignInConfig): Promise<string> {
  const pem = cfg.privateKey.replace(/-----[^-]+-----/g, "").replace(/\s+/g, "");
  const key = await crypto.subtle.importKey(
    "pkcs8",
    b64ToBytes(pem),
    { name: "ECDSA", namedCurve: "P-256" },
    false,
    ["sign"],
  );

  const now = Math.floor(Date.now() / 1000);
  const header = { alg: "ES256", kid: cfg.keyId, typ: "JWT" };
  const claims = {
    iss: cfg.teamId,
    iat: now,
    exp: now + 300,
    aud: "https://appleid.apple.com",
    sub: cfg.clientId,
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

/** Apple's error code from a failed token/revoke call, or the HTTP status. */
async function appleError(res: Response): Promise<string> {
  try {
    const body = await readResponseJsonCapped(res, 16 * 1024, 15_000) as { error?: unknown };
    if (typeof body?.error === "string") return body.error.slice(0, 80);
  } catch {
    /* Not JSON — fall through to the status. */
  }
  return `http_${res.status}`;
}

/**
 * Exchange a fresh authorization code for a refresh token plus the Apple
 * subject it was issued to, or `null`.
 */
async function exchangeAuthorizationCode(
  code: string,
  cfg: AppleSignInConfig,
  clientSecret: string,
  doFetch: typeof fetch,
): Promise<{ refreshToken: string; subject: string | null } | null> {
  const form = new URLSearchParams({
    client_id: cfg.clientId,
    client_secret: clientSecret,
    code,
    grant_type: "authorization_code",
  });
  const res = await doFetch(TOKEN_URL, {
    method: "POST",
    headers: { "Content-Type": "application/x-www-form-urlencoded" },
    body: form,
    redirect: "error",
    signal: AbortSignal.timeout(15_000),
  });
  if (!res.ok) {
    console.error("apple-signin-revoke: code exchange failed", await appleError(res));
    return null;
  }
  const body = await readResponseJsonCapped(res, 64 * 1024, 15_000) as {
    refresh_token?: unknown;
    id_token?: unknown;
  };
  if (typeof body?.refresh_token !== "string" || body.refresh_token.length > 8192) return null;
  return { refreshToken: body.refresh_token, subject: appleSubject(body?.id_token, cfg.clientId) };
}

/**
 * Revoke the Apple grant for one deletion.
 *
 * Never throws: every failure — unconfigured secrets, no token, a network
 * error, an Apple error — comes back as an outcome, and the caller deletes
 * the account regardless. Every outcome is logged, so a skipped revocation
 * is visible in the function logs rather than silent.
 *
 * `appleSubjects` are the Apple identities of the account being deleted.
 * The exchanged code's subject must be one of them, or nothing is revoked
 * (SEC-13, see the header).
 *
 * `deps` exists for tests: pass a config and a stub `fetch` instead of
 * reading secrets and calling Apple.
 */
export async function revokeAppleTokens(
  input: { authorizationCode?: string; appleSubjects: readonly string[] },
  deps: { config?: AppleSignInConfig | null; fetchImpl?: typeof fetch } = {},
): Promise<AppleRevokeOutcome> {  const cfg = deps.config === undefined ? appleSignInConfig() : deps.config;
  const doFetch = deps.fetchImpl ?? fetch;
  try {
    if (!cfg) {
      console.error(
        "apple-signin-revoke: skipped, APPLE_SIGNIN_TEAM_ID / APPLE_SIGNIN_KEY_ID / " +
          "APPLE_SIGNIN_PRIVATE_KEY / APPLE_SIGNIN_CLIENT_ID not all configured",
      );
      return { status: "not_configured" };
    }

    if (!input.authorizationCode) {
      console.error(
        "apple-signin-revoke: skipped, no apple_authorization_code supplied — the client " +
          "must send a fresh authorization code at deletion time",
      );
      return { status: "no_token" };
    }
    if (input.appleSubjects.length === 0) {
      /* An Apple identity with no subject on record cannot be matched, so
         no code can be proven to belong to it. Refuse rather than guess. */
      console.error("apple-signin-revoke: skipped, the account's Apple subject is unknown");
      return { status: "failed", detail: "identity_unknown" };
    }
    const exchanged = await exchangeAuthorizationCode(
      input.authorizationCode,
      cfg,
      await signInClientSecret(cfg),
      doFetch,
    );
    if (!exchanged) {
      return { status: "failed", detail: "code_exchange_failed" };
    }
    if (!exchanged.subject || !input.appleSubjects.includes(exchanged.subject)) {
      /* The code was minted for somebody else's Apple ID (or Apple's answer
         named nobody). Revoking it would end another person's grant. */
      console.error("apple-signin-revoke: skipped, the code belongs to a different Apple ID");
      return { status: "failed", detail: "identity_mismatch" };
    }
    const refreshToken = exchanged.refreshToken;

    const form = new URLSearchParams({
      client_id: cfg.clientId,
      client_secret: await signInClientSecret(cfg),
      token: refreshToken,
      token_type_hint: "refresh_token",
    });
    const res = await doFetch(REVOKE_URL, {
      method: "POST",
      headers: { "Content-Type": "application/x-www-form-urlencoded" },
      body: form,
      redirect: "error",
      signal: AbortSignal.timeout(15_000),
    });
    if (!res.ok) {
      const detail = await appleError(res);
      console.error("apple-signin-revoke: Apple refused the revocation", detail);
      return { status: "failed", detail };
    }
    await res.body?.cancel().catch(() => {});
    console.log("apple-signin-revoke: revoked");
    return { status: "revoked" };
  } catch (e) {
    console.error("apple-signin-revoke: threw, deletion continues", e);
    return { status: "failed", detail: "thrown" };
  }
}

/**
 * The smallest slice of the Supabase admin client this helper needs: the
 * one call that lists a user's identities. Kept structural so tests can
 * pass a stub and the handler can pass its real client.
 */
/**
 * One row of `user.identities`. GoTrue serialises the provider's own user
 * id as `id` (the Apple `sub` for an Apple identity); `identity_data.sub`
 * carries the same value from the provider's claims.
 */
export interface AppleIdentityRow {
  provider?: string;
  id?: string;
  identity_data?: Record<string, unknown> | null;
}

/** Every Apple subject on record for these identities. */
export function appleSubjectsOf(identities: readonly AppleIdentityRow[]): string[] {
  const out = new Set<string>();
  for (const i of identities) {
    if (i.provider !== "apple") continue;
    if (typeof i.id === "string" && i.id) out.add(i.id);
    const sub = i.identity_data?.sub;
    if (typeof sub === "string" && sub) out.add(sub);
  }
  return [...out];
}

export interface AppleIdentityAdmin {
  auth: {
    admin: {
      getUserById(userId: string): Promise<{
        data: { user: { identities?: Array<AppleIdentityRow> | null } | null };
        error: { message: string } | null;
      }>;
    };
  };
}

/**
 * Revoke the Apple grant for one deletion, if the account has one — and
 * never fail the deletion for it.
 *
 * The two stages are separated on purpose, because they fail differently:
 *
 *   1. Listing identities. A failure here means "unknown", and "unknown"
 *      is treated as "no Apple identity": logged, no revocation
 *      attempted, deletion continues. Returning an error to the caller
 *      would block the deletion over a lookup the deletion does not
 *      need, and the account is the thing the person asked to lose.
 *   2. Revocation itself, for Apple-linked accounts only. Handled inside
 *      `revokeAppleTokens`, which never throws and reports every outcome.
 *
 * This lives here, not in `delete-account`, because the deployable gate
 * requires every `error` branch in the handler to answer 4xx/5xx — the
 * right rule for a deletion step, the wrong answer for a best-effort
 * preamble whose failure must never change the response. The fence is
 * structural: this function returns `void` and cannot throw, so the
 * handler has no error branch here to get wrong. `deps` exists for
 * tests, as on `revokeAppleTokens`.
 */
export async function revokeAppleGrantIfLinked(
  admin: AppleIdentityAdmin,
  userId: string,
  input: { authorizationCode?: string },
  deps: { config?: AppleSignInConfig | null; fetchImpl?: typeof fetch } = {},
): Promise<void> {
  let identities: Array<AppleIdentityRow> | null | undefined;
  try {
    const { data, error } = await admin.auth.admin.getUserById(userId);
    if (error) {
      console.error("apple-signin-revoke: could not list identities", error.message);
      return;
    }
    identities = data.user?.identities;
  } catch (e) {
    /* Revocation must never fail a deletion. Logged, then forgotten. */
    console.error("apple-signin-revoke: skipped after an error", e);
    return;
  }
  if (!(identities ?? []).some((i) => i.provider === "apple")) return;
  await revokeAppleTokens(
    { authorizationCode: input.authorizationCode, appleSubjects: appleSubjectsOf(identities ?? []) },
    deps,
  );
}
