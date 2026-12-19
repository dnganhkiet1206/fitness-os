/**
 * The gate every AI function stands behind.
 *
 * All five used to check the caller like this:
 *
 *     const { data } = await supabase.auth.getClaims(token);
 *     if (error || !data?.claims) return 401;
 *     const userId = data.claims.sub;
 *
 * which asks only *"is this a validly-signed token for this project?"* —
 * and the publishable anon key is exactly that. It is a project-signed JWT
 * whose claims are `{iss, ref, role: "anon", iat, exp}`, so `getClaims`
 * verified it, the check passed, and `userId` came out `undefined`. Since
 * nothing returned early between there and the gateway call, anyone holding
 * the anon key — which ships inside the app binary — could spend this
 * project's AI credits. `requireUser` asks the two further questions
 * that close it: is there a subject, and is the role `authenticated`.
 *
 * `verify_jwt = false` stays in config.toml: the functions read the header
 * themselves so they can forward the caller's token to PostgREST and keep
 * RLS in force. The platform gate would only duplicate this one.
 */

import { createClient, type SupabaseClient } from "https://esm.sh/@supabase/supabase-js@2.119.0";
import type { AiCallOutcome, ProviderAttemptRecorder, ProviderAttemptUpdate } from "./ai.ts";
import { readResponseJsonCapped, readStreamCapped, utf8Bytes } from "./caps.ts";
export { readResponseTextCapped } from "./caps.ts";

/**
 * Database nằm ở đâu — cho một function có thể KHÔNG được deploy cạnh nó.
 *
 * ── vì sao cần ba biến này ──
 *
 * (Lịch sử) Các function AI từng gọi gateway Lovable bằng khoá chỉ nằm trong
 * project Lovable cũ, nên từng phải ở lại đó và trỏ sang database mới. Từ
 * 16/10 chúng chạy trong project của ASCND bằng khoá Gemini (`ASCND_AI_*`), và
 * 28/10 mặc định Lovable bị gỡ hẳn — ba biến dưới vẫn giữ cho trường hợp một
 * function chạy ở project khác database.
 *
 * Đường còn lại là để chúng ở project cũ và trỏ vào database MỚI. Nhưng
 * `SUPABASE_URL`, `SUPABASE_ANON_KEY` và `SUPABASE_SERVICE_ROLE_KEY` do nền tảng
 * tự tiêm và luôn trỏ về project chứa function — không đặt đè được, và cũng
 * không nên: chúng là danh tính của chính runtime đó.
 *
 * Nên ba tên riêng. Không đặt gì thì dùng biến nền tảng và mọi thứ chạy y như
 * cũ; đặt vào thì phải đặt ĐỦ CẢ BA (all-or-none, xem `resolveDbConfig`) và
 * function đọc database khác. Ngày các function này về được project mới, xoá
 * cả ba secret là xong, không phải sửa một dòng code.
 *
 * ── và vì sao cả BA, không phải chỉ URL ──
 *
 * `requireUser` bên dưới xác thực token của người gọi bằng chính client này.
 * Token do project MỚI cấp, nên nó chỉ verify được ở project mới. Dời địa chỉ
 * mà giữ khoá cũ thì mọi request đều 401 — xác thực và truy vấn phải dời cùng
 * nhau hoặc không dời gì cả.
 */
/**
 * The resolved database identity: URL plus the two keys that belong to it.
 *
 * The `ASCND_DB_*` override is all-or-none and fail-closed. Setting any one
 * of the three requires all three, an `https://<project-ref>.supabase.co`
 * URL, and keys whose JWT `ref` claim (and `role`) match that project.
 * Anything else throws before a client is built, so a partial or mistyped
 * override can never send the platform service key to another project (or
 * over plaintext). With no override set, the platform-injected values are
 * used unchanged — they are the runtime's own identity.
 *
 * Override `ASCND_DB_*` là all-or-none, fail-closed: đặt một biến thì phải
 * đặt đủ ba, URL HTTPS đúng project ref, và `ref`/`role` trong JWT của hai
 * khoá phải khớp project ấy. Sai bất cứ điều nào thì ném lỗi trước khi tạo
 * client — khoá service không bao giờ bị gửi sang project khác hay qua HTTP.
 * Không đặt biến nào thì dùng nguyên biến nền tảng.
 */
export interface DbConfig {
  url: string;
  anonKey: string;
  serviceKey: string;
}

const OVERRIDE_NAMES = ["ASCND_DB_URL", "ASCND_DB_ANON_KEY", "ASCND_DB_SERVICE_KEY"] as const;

function jwtClaims(key: string): Record<string, unknown> | null {
  const parts = key.split(".");
  if (parts.length !== 3 || parts.some((p) => !p)) return null;
  try {
    const payload = parts[1].replace(/-/g, "+").replace(/_/g, "/");
    const padded = payload.padEnd(Math.ceil(payload.length / 4) * 4, "=");
    const parsed: unknown = JSON.parse(atob(padded));
    return parsed && typeof parsed === "object" && !Array.isArray(parsed)
      ? parsed as Record<string, unknown>
      : null;
  } catch {
    return null;
  }
}

export function resolveDbConfig(getEnv: (name: string) => string | undefined): DbConfig {
  const override = OVERRIDE_NAMES.map((name) => getEnv(name));
  if (override.every((value) => value === undefined)) {
    return {
      url: getEnv("SUPABASE_URL")!,
      anonKey: getEnv("SUPABASE_ANON_KEY")!,
      serviceKey: getEnv("SUPABASE_SERVICE_ROLE_KEY")!,
    };
  }
  // Names only in the message — never a value.
  const fail = (reason: string): never => {
    throw new Error(`ASCND_DB_URL/ASCND_DB_ANON_KEY/ASCND_DB_SERVICE_KEY override invalid: ${reason}`);
  };
  const [rawUrl, anonKey, serviceKey] = override.map((value) => value?.trim());
  if (!rawUrl || !anonKey || !serviceKey) {
    fail("all three must be set together (partial override)");
  }
  let url: URL;
  try {
    url = new URL(rawUrl!);
  } catch {
    fail("ASCND_DB_URL is not a URL");
  }
  const host = /^([a-z0-9-]+)\.supabase\.co$/.exec(url!.hostname);
  if (
    url!.protocol !== "https:" || !host || url!.username || url!.password ||
    (url!.port && url!.port !== "443") || url!.search || url!.hash ||
    (url!.pathname !== "/" && url!.pathname !== "")
  ) {
    fail("ASCND_DB_URL must be https://<project-ref>.supabase.co");
  }
  const projectRef = host![1];
  const anon = jwtClaims(anonKey!);
  const service = jwtClaims(serviceKey!);
  if (anon?.ref !== projectRef || anon?.role !== "anon") {
    fail("ASCND_DB_ANON_KEY does not belong to the ASCND_DB_URL project");
  }
  if (service?.ref !== projectRef || service?.role !== "service_role") {
    fail("ASCND_DB_SERVICE_KEY does not belong to the ASCND_DB_URL project");
  }
  return { url: rawUrl!, anonKey: anonKey!, serviceKey: serviceKey! };
}

export const dbConfig = (): DbConfig => resolveDbConfig((name) => Deno.env.get(name));
// Each accessor validates the whole triple before returning any piece, so no
// caller can obtain (and send) a key from an unvalidated override.
export const dbUrl = () => dbConfig().url;
export const dbAnonKey = () => dbConfig().anonKey;
export const dbServiceKey = () => dbConfig().serviceKey;

export const corsHeaders = {
  "Access-Control-Allow-Origin": "*",
  "Access-Control-Allow-Headers":
    "authorization, x-client-info, apikey, content-type, idempotency-key, x-supabase-client-platform, x-supabase-client-platform-version, x-supabase-client-runtime, x-supabase-client-runtime-version",
};

/**
 * Lỗi trả cho client: một MÃ, không phải một câu chuyện.
 *
 * ── rò rỉ nó bịt ──
 *
 * Cả sáu function AI từng trả `e instanceof Error ? e.message : "Unknown error"`.
 * Bất kỳ lỗi nào ném ra đều đi nguyên văn qua mạng — kể cả câu nêu tên biến nhà
 * cung cấp, và kể cả lỗi DNS/TLS của `fetch`, thứ mang theo đúng hostname mình
 * đang gọi.
 *
 * `native/src/lib/edge.ts` đã cẩn thận ở đầu bên kia: nó giữ `raw` nhưng "never
 * shown to a user". Nên đây không phải rò rỉ tới mắt người dùng — nó là rò rỉ
 * TỚI ĐƯỜNG TRUYỀN, và nằm lại trong mọi bản bắt gói, log crash hay proxy trung
 * gian. Một client không hiển thị nó vẫn là một client đã nhận nó.
 *
 * ── vì sao một mã chứ không phải một câu tử tế ──
 *
 * Câu tử tế là việc của app, nơi biết ngôn ngữ người dùng đang đọc. Server chỉ
 * cần nói CHUYỆN GÌ đã xảy ra ở mức phân loại được, và mã thì dịch được, ghi log
 * được, và không mang theo thứ gì nó không định nói.
 *
 * Bản đầy đủ vẫn được ghi — ở server, nơi nó thuộc về.
 */
export function opaque(e: unknown, code: string, status = 500): Response {
  console.error(code, e);
  return json({ error: code }, status);
}

export function json(body: unknown, status = 200): Response {
  return new Response(JSON.stringify(body), {
    status,
    headers: { ...corsHeaders, "Content-Type": "application/json" },
  });
}

/**
 * POST-only gate shared by every Edge handler. OPTIONS is answered by the
 * handler's CORS branch before this; anything else that is not POST is a 405
 * before auth, body reads, RPCs, Apple, or a provider can be reached.
 */
export function postOnly(req: Request): Response | null {
  if (req.method === "POST") return null;
  return new Response(JSON.stringify({ error: "method_not_allowed" }), {
    status: 405,
    headers: { ...corsHeaders, "Content-Type": "application/json", Allow: "POST, OPTIONS" },
  });
}

/**
 * The raw request body under a byte ceiling, or the 413/400 to send back.
 *
 * The declared `content-length` is refused first, then the stream is read
 * chunk by chunk and abandoned the moment it passes `maxBytes`, so a chunked
 * body with no length header cannot get round it either (AUD-82). Checking a
 * field's length after `req.json()`/`formData()` checks nothing, because by
 * then the whole body has been buffered.
 *
 * A request without a readable stream (the Node harnesses in `native/tools`
 * build plain objects with only `json()`) falls back to that method and the
 * serialized value is measured; the real runtime always has `req.body` for a
 * POST that carries one.
 */
export async function readRequestBytes(
  req: Request,
  maxBytes: number,
  errors: { tooLarge?: string; badRequest?: string } = {},
): Promise<Uint8Array<ArrayBuffer> | Response> {
  const tooLarge = () => json({ error: errors.tooLarge ?? "payload_too_large" }, 413);
  const declared = Number(req.headers.get("content-length"));
  if (Number.isFinite(declared) && declared > maxBytes) return tooLarge();
  const stream = (req as { body?: ReadableStream<Uint8Array> | null }).body;
  if (stream && typeof stream.getReader === "function") {
    const read = await readStreamCapped(stream, maxBytes);
    if (!read.ok) return read.reason === "too_large" ? tooLarge() : json({ error: errors.badRequest ?? "invalid_body" }, 400);
    return read.bytes;
  }
  // A real POST with no body has body === null but still carries json()/text()
  // methods that throw on an empty body; that is {}, not a harness fallback.
  if (typeof Request !== "undefined" && req instanceof Request) return new Uint8Array();
  const plain = req as unknown as {
    json?: () => Promise<unknown>;
    text?: () => Promise<string>;
  };
  try {
    if (typeof plain.json === "function") {
      const value = await plain.json();
      const text = JSON.stringify(value) ?? "";
      if (utf8Bytes(text) > maxBytes) return tooLarge();
      return new TextEncoder().encode(text);
    }
    if (typeof plain.text === "function") {
      const text = await plain.text();
      if (utf8Bytes(text) > maxBytes) return tooLarge();
      return new TextEncoder().encode(text);
    }
  } catch {
    return json({ error: errors.badRequest ?? "invalid_body" }, 400);
  }
  return new Uint8Array();
}

/**
 * The request body as a JSON object under a per-handler byte ceiling, or the
 * 413/400 to send back.
 *
 * For handlers that spend AI quota: the body must be judged BEFORE `aiGate`,
 * which counts a call whether or not the gateway is reached. The first
 * version read bodies as `req.json().catch(() => ({}))` — an unparseable body
 * became `{}`, went through the gate and cost a call (and a paid provider
 * request with empty input) for nothing (Master Audit 28/11, SEC-19).
 *
 * An EMPTY body still means `{}` where the handler's fields all have
 * defaults. Anything non-empty that is not a JSON object is a 400, and
 * anything past `maxBytes` is a 413 before a provider, Apple, or an RPC.
 */
// deno-lint-ignore no-explicit-any -- the same type `req.json()` gives, so the handlers keep their field checks unchanged
export async function readJsonBody(req: Request, maxBytes = 64 * 1024, opts: { allowEmpty?: boolean } = {}): Promise<Record<string, any> | Response> {
  const bytes = await readRequestBytes(req, maxBytes, { badRequest: "invalid_json" });
  if (bytes instanceof Response) {
    // Preserve this reader's established error code for a malformed body.
    if (bytes.status === 400) return json({ error: "invalid_json" }, 400);
    return bytes;
  }
  const text = new TextDecoder().decode(bytes);
  if (text.trim() === "") {
    return opts.allowEmpty === false ? json({ error: "invalid_json" }, 400) : {};
  }
  try {
    const parsed: unknown = JSON.parse(text);
    if (parsed && typeof parsed === "object" && !Array.isArray(parsed)) {
      // deno-lint-ignore no-explicit-any
      return parsed as Record<string, any>;
    }
  } catch {
    /* fall through */
  }
  return json({ error: "invalid_json" }, 400);
}

/**
 * The request body parsed as JSON under a byte ceiling — or the 413 / 400 to
 * send back. Kept for `store-webhook`, whose error vocabulary predates the
 * shared object reader above; both now read through `readRequestBytes`.
 */
export async function readJsonCapped(req: Request, maxBytes: number): Promise<{ value: unknown } | Response> {
  const bytes = await readRequestBytes(req, maxBytes, {
    tooLarge: "Payload too large",
    badRequest: "Bad request",
  });
  if (bytes instanceof Response) return bytes;
  try {
    return { value: JSON.parse(new TextDecoder().decode(bytes)) };
  } catch {
    return json({ error: "Bad request" }, 400);
  }
}

export interface Caller {
  userId: string;
  supabase: SupabaseClient;
  /** The verified token's claims — `delete-account` reads `amr` (SEC-06). */
  claims: Record<string, unknown>;
}

/**
 * Returns the caller, or the 401 to send back.
 *
 * The client is built on the anon key with the caller's token forwarded, so
 * every query it makes is still governed by RLS — this never runs as
 * `service_role`.
 */
export async function requireUser(req: Request): Promise<Caller | Response> {
  const authHeader = req.headers.get("Authorization");
  if (!authHeader?.startsWith("Bearer ")) return json({ error: "Missing auth" }, 401);

  const supabase = createClient(
    dbUrl(),
    dbAnonKey(),
    { global: { headers: { Authorization: authHeader } } },
  );

  const token = authHeader.replace("Bearer ", "");
  const { data, error } = await supabase.auth.getClaims(token);
  const claims = data?.claims as
    | { sub?: string; role?: string; aud?: string | string[]; [k: string]: unknown }
    | undefined;

  // `sub` is what the anon key lacks; `role` is what tells a user token from
  // a service one. Both, or nothing.
  /*
    `aud` cũng phải là "authenticated", không chỉ `role`.

    Hai claim này thường đi cùng nhau, và chính vì thế mà kiểm một cái rồi bỏ
    cái kia nghe như đủ. Chúng trả lời hai câu khác nhau: `role` nói token này
    NÓI nó là gì, `aud` nói token này được cấp CHO AI. Một token được cấp cho
    một đối tượng khác mà mang role đúng thì vẫn không phải token của app này.

    `aud` có thể là chuỗi hoặc mảng theo chuẩn JWT, nên phải nhận cả hai dạng —
    kiểm bằng `===` trên một mảng thì luôn sai, và cái sai đó chặn hết mọi người
    dùng thật.
  */
  const aud = Array.isArray(claims?.aud) ? claims.aud : [claims?.aud];
  if (error || !claims?.sub || claims.role !== "authenticated" || !aud.includes("authenticated")) {
    return json({ error: "Unauthorized" }, 401);
  }

  return { userId: claims.sub, supabase, claims };
}

/**
 * One call's worth of this user's daily quota, or `false` if they are out.
 *
 * The ceilings live in the database (`public.claim_ai_call`), not here and
 * not in the client, so calling the RPC directly gains nothing — a user can
 * only burn their own allowance.
 *
 * ── it used to fail open, and that was the right call for a free app ──
 *
 * The reasoning was: the migration creating the RPC might not be applied yet,
 * and an unapplied migration must not take the AI offline. Under that rule an
 * error meant "allow".
 *
 * That trade stops being worth it the moment the app charges money. The thing
 * on the other side of this call is a paid gateway, and the failure mode of
 * failing open is an unbounded bill with no ceiling and no alert — a cost that
 * arrives as an invoice rather than as a bug report. Failing closed costs an
 * outage, which is loud, bounded, and fixed by applying a migration that is
 * already in the repository.
 *
 * So: no quota counter, no AI. If this ever starts returning 503 in production,
 * the fix is to apply `20260729120000_ai_usage_quota.sql`, not to soften this.
 */
/** Reservation state returned by the atomic server-side gate. */
export type Gate = "ok" | "overage" | "denied" | "duplicate" | "conflict" | "paused";
export interface AiReservation {
  status: Gate;
  reservationId: string | null;
  userId: string;
  kind: string;
  overage: boolean;
  reservedTokens: number;
  /** An earlier provider attempt may have been billed without answering. */
  uncertainAttempt: boolean;
  /** Final provider attempt behind the returned response, for usage evidence. */
  attemptId?: string | null;
}

export function serviceClient(): SupabaseClient {
  return createClient(dbUrl(), dbServiceKey(), { auth: { persistSession: false } });
}

/**
 * The client-supplied logical-operation key, or null. Never invent one here:
 * a server-generated key makes every retry a new operation, so a missing or
 * malformed key fails closed instead of silently losing idempotency.
 */
export function validIdempotencyKey(req?: Request): string | null {
  const supplied = req?.headers.get("Idempotency-Key")?.trim() ?? "";
  return /^[A-Za-z0-9._:-]{16,128}$/.test(supplied) ? supplied : null;
}

/** Canonical JSON for fingerprinting: object keys sorted, array order kept. */
export function canonicalJson(value: unknown): string {
  if (value === null || typeof value !== "object") return JSON.stringify(value) ?? "null";
  if (Array.isArray(value)) return `[${value.map(canonicalJson).join(",")}]`;
  const entries = Object.entries(value as Record<string, unknown>)
    .filter(([, v]) => v !== undefined)
    .sort(([a], [b]) => a < b ? -1 : a > b ? 1 : 0);
  return `{${entries.map(([k, v]) => `${JSON.stringify(k)}:${canonicalJson(v)}`).join(",")}}`;
}

/**
 * SHA-256 of kind + canonical request body. The reservation stores only this
 * fingerprint, never the payload. Reusing a logical key with another kind or
 * payload conflicts in the RPC; an identical replay is duplicate and never
 * dispatches, burns quota, or moves credits a second time.
 */
export async function payloadFingerprint(kind: string, payload: unknown): Promise<string> {
  const bytes = new TextEncoder().encode(`${kind}\n${canonicalJson(payload)}`);
  const digest = await crypto.subtle.digest("SHA-256", bytes);
  return [...new Uint8Array(digest)].map((b) => b.toString(16).padStart(2, "0")).join("");
}

/**
 * Atomically claim quota and reserve the maximum overage charge.
 *
 * The user id comes from requireUser's verified JWT. Accounting RPCs are
 * service-role only, so a client cannot reserve/settle/release directly or
 * choose another account. A duplicate idempotency key never reaches the
 * provider a second time; callers return a conflict response for it.
 */
export async function aiGate(
  _supabase: SupabaseClient,
  kind: string,
  userId: string | undefined,
  req: Request | undefined,
  payload: unknown,
): Promise<AiReservation> {
  const denied: AiReservation = {
    status: "denied", reservationId: null, userId: userId ?? "", kind,
    overage: false, reservedTokens: 0, uncertainAttempt: false,
  };
  const key = validIdempotencyKey(req);
  if (!userId || !key) {
    if (userId) console.error(`aiGate ${kind}: missing/invalid Idempotency-Key — refusing`);
    return denied;
  }
  // An admin paused this feature: refuse before reserving, so no quota is spent
  // and the provider is never called (`ai_feature_switches`, 2026-12-14).
  if (await featurePaused(kind)) return { ...denied, status: "paused" };
  let data: unknown;
  let error: { message?: string } | null = null;
  try {
    ({ data, error } = await serviceClient().rpc("reserve_ai_operation", {
      p_user_id: userId,
      p_kind: kind,
      p_idempotency_key: key,
      p_payload_fingerprint: await payloadFingerprint(kind, payload),
    }));
  } catch (e) {
    error = { message: e instanceof Error ? e.message : String(e) };
  }
  const row = Array.isArray(data) ? data[0] : data;
  if (error || !row) {
    console.error(`reserve_ai_operation failed (${error?.message ?? "no row"}) — refusing ${kind}`);
    return denied;
  }
  if (row.status === "reserved" && row.reservation_id) {
    return {
      status: row.gate === "overage" ? "overage" : "ok",
      reservationId: row.reservation_id,
      userId,
      kind,
      overage: row.gate === "overage",
      reservedTokens: Number(row.reserved_tokens ?? 0),
      uncertainAttempt: false,
    };
  }
  if (String(row.status).startsWith("duplicate_")) {
    return { ...denied, status: "duplicate", reservationId: row.reservation_id ?? null };
  }
  if (row.status === "conflict") {
    return { ...denied, status: "conflict", reservationId: row.reservation_id ?? null };
  }
  return denied;
}

/**
 * Claim one fixed-window rate-limit attempt (limits hardcoded in SQL by
 * bucket shape). Fails closed: an RPC error is "unavailable", never a
 * silent pass — callers answer 429 when limited, 503 when unavailable
 * (webhook: Apple retries) instead of spending Apple API quota uncounted.
 */
export type RateLimitClaim = "allowed" | "limited" | "unavailable";
export async function claimRateLimit(bucket: string): Promise<RateLimitClaim> {
  try {
    const { data, error } = await serviceClient().rpc("claim_edge_rate_limit", {
      p_bucket: bucket,
    });
    if (error) {
      console.error(`claim_edge_rate_limit failed (${error.message}) — refusing`);
      return "unavailable";
    }
    return data === true ? "allowed" : "limited";
  } catch (e) {
    console.error("claim_edge_rate_limit failed", e instanceof Error ? e.message : String(e));
    return "unavailable";
  }
}

async function accountingRpc(name: string, args: Record<string, unknown>): Promise<string | null> {
  for (let attempt = 0; attempt < 2; attempt++) {
    try {
      const { data, error } = await serviceClient().rpc(name, args);
      if (!error) return typeof data === "string" ? data : null;
      console.error(`${name} failed (${error.message}) attempt ${attempt + 1}`);
    } catch (e) {
      console.error(`${name} failed (${e instanceof Error ? e.message : String(e)}) attempt ${attempt + 1}`);
    }
  }
  return null;
}

async function attemptRpc(
  name: string,
  args: Record<string, unknown>,
): Promise<unknown | null> {
  for (let attempt = 0; attempt < 2; attempt++) {
    try {
      const { data, error } = await serviceClient().rpc(name, args);
      if (!error) return data;
      console.error(`${name} failed (${error.message}) attempt ${attempt + 1}`);
    } catch (e) {
      console.error(`${name} failed (${e instanceof Error ? e.message : String(e)}) attempt ${attempt + 1}`);
    }
  }
  return null;
}

/**
 * Service-role provider-attempt recorder for one reservation.
 *
 * The attempt UUID is generated once per dispatch and reused across RPC
 * retries, so a lost RPC response cannot create a second evidence row.
 * Evidence writes never change credits; begin/dispatching failure is
 * fail-closed in callAI because an unrecorded dispatch cannot reconcile.
 */
export function providerAttemptRecorder(reservation: AiReservation): ProviderAttemptRecorder {
  return {
    async begin(evidence) {
      if (!reservation.reservationId) return null;
      const attemptId = crypto.randomUUID();
      const data = await attemptRpc("begin_ai_provider_attempt", {
        p_attempt_id: attemptId,
        p_reservation_id: reservation.reservationId,
        p_user_id: reservation.userId,
        p_provider_slot: evidence.providerSlot,
        p_provider_label: evidence.providerLabel,
        p_model: evidence.model,
      });
      const row = Array.isArray(data) ? data[0] : data;
      return row && (row.status === "created" || row.status === "duplicate")
        ? String(row.attempt_id ?? attemptId)
        : null;
    },
    async dispatching(attemptId) {
      const result = await attemptRpc("mark_ai_provider_attempt_dispatching", {
        p_attempt_id: attemptId,
        p_user_id: reservation.userId,
      });
      return result === "dispatching" || result === "duplicate";
    },
    finish(attemptId, update) {
      return recordAttemptEvidence(reservation, attemptId, update);
    },
  };
}

async function recordAttemptEvidence(
  reservation: AiReservation,
  attemptId: string | null | undefined,
  update: ProviderAttemptUpdate,
): Promise<boolean> {
  if (!attemptId) return false;
  const result = await attemptRpc("record_ai_provider_attempt_evidence", {
    p_attempt_id: attemptId,
    p_user_id: reservation.userId,
    p_dispatch_state: update.dispatchState,
    p_provider_request_id: update.providerRequestId ?? null,
    p_http_status: update.httpStatus ?? null,
    p_error_category: update.errorCategory ?? null,
    p_prompt_tokens: update.promptTokens ?? null,
    p_completion_tokens: update.completionTokens ?? null,
    p_total_tokens: update.totalTokens ?? null,
    p_usage_state: update.usageState ?? "unknown",
    p_cost_state: update.costState ?? "unknown",
    p_provider_cost_minor: update.providerCostMinor ?? null,
    p_provider_cost_currency: update.providerCostCurrency ?? null,
    p_evidence_ref: update.evidenceRef ?? null,
  });
  if (result !== "recorded") {
    console.error(`provider attempt evidence unresolved ${reservation.kind}: ${String(result ?? "rpc_failed")}`);
    return false;
  }
  return true;
}

/** Settle with trusted provider usage; missing usage becomes uncertain. */
export interface ProviderUsageEvidence {
  promptTokens?: number | null;
  completionTokens?: number | null;
  totalTokens?: number | null;
}

export interface RecordTokensDeps {
  recordEvidence?: (
    reservation: AiReservation,
    attemptId: string | null | undefined,
    update: ProviderAttemptUpdate,
  ) => Promise<boolean>;
  settle?: (reservation: AiReservation, tokens: number) => Promise<string | null>;
  release?: (
    reservation: AiReservation,
    outcome: "known_failed" | "uncertain",
    errorCode: string,
  ) => Promise<void>;
}

export async function recordTokens(
  _supabase: SupabaseClient,
  kind: string,
  tokens: number,
  reservation: AiReservation,
  usage?: ProviderUsageEvidence,
  deps: RecordTokensDeps = {},
): Promise<void> {
  if (!reservation.reservationId) return;
  const release = deps.release ?? releaseReservation;
  const totalTokens = Number.isFinite(tokens) && tokens > 0 ? Math.round(tokens) : null;
  const evidenceRecorded = await (deps.recordEvidence ?? recordAttemptEvidence)(
    reservation,
    reservation.attemptId,
    {
      dispatchState: "completed",
      promptTokens: usage?.promptTokens ?? null,
      completionTokens: usage?.completionTokens ?? null,
      totalTokens: usage?.totalTokens ?? totalTokens,
      usageState: totalTokens === null ? "unavailable" : "reported",
      errorCategory: totalTokens === null ? "missing_usage" : null,
    },
  );
  const usageMismatch =
    (usage?.totalTokens != null && totalTokens != null && usage.totalTokens !== totalTokens) ||
    (usage?.promptTokens != null && usage?.completionTokens != null &&
      usage?.totalTokens != null &&
      usage.promptTokens + usage.completionTokens !== usage.totalTokens);
  if (!evidenceRecorded || usageMismatch) {
    // Provider execution happened (or may have), but its evidence is not
    // verified. Terminal settlement would destroy the reconciliation path:
    // keep the full hold uncertain, never known-failed/release it.
    console.error(`EVIDENCE_UNRESOLVED ${kind} — settlement blocked, reservation held uncertain`);
    await release(reservation, "uncertain", "evidence_unresolved");
    return;
  }
  if (reservation.uncertainAttempt) {
    // A fallback answered, but an earlier attempt may also have been billed
    // for an unknown amount. Settling only the fallback's usage would
    // release the rest of the hold on a guess: keep the full hold as an
    // uncertain anomaly until provider evidence reconciles it.
    console.error(`UNCERTAIN_ATTEMPT ${kind} — fallback usage ${tokens}; reservation held uncertain`);
    await release(reservation, "uncertain", "provider_uncertain_fallback");
    return;
  }
  if (!Number.isFinite(tokens) || tokens <= 0) {
    console.error(`UNMETERED ${kind} — provider usage missing; reservation held uncertain`);
    await release(reservation, "uncertain", "missing_usage");
    return;
  }
  const result = deps.settle
    ? await deps.settle(reservation, Math.round(tokens))
    : await accountingRpc("settle_ai_operation", {
      p_reservation_id: reservation.reservationId,
      p_user_id: reservation.userId,
      p_actual_tokens: Math.round(tokens),
      p_provider_ref: null,
    });
  if (result !== "settled") {
    console.error(`settle_ai_operation unresolved ${kind}: ${result ?? "rpc_failed"}`);
    if (result === null) await release(reservation, "uncertain", "settlement_failed");
  }
}

/**
 * Classify a provider failure for accounting. Only a provably undispatched
 * call (no provider configured) or a definitive rejection releases the hold
 * as known_failed. An unreachable/timed-out attempt, a 408/5xx, or any
 * earlier uncertain attempt keeps the hold as uncertain — the provider may
 * still have processed and billed the request.
 */
export function providerFailureOutcome(
  outcome: AiCallOutcome,
): { outcome: "known_failed" | "uncertain"; errorCode: string } {
  if (outcome.kind === "no_provider") return { outcome: "known_failed", errorCode: "provider_unavailable" };
  if (outcome.kind === "too_large") return { outcome: "known_failed", errorCode: "prompt_too_large" };
  if (outcome.kind === "evidence_unavailable") {
    return outcome.uncertainAttempt
      ? { outcome: "uncertain", errorCode: "provider_uncertain" }
      : { outcome: "known_failed", errorCode: "evidence_unavailable" };
  }
  if (outcome.kind === "unreachable") return { outcome: "uncertain", errorCode: "provider_unreachable" };
  if (outcome.kind === "aborted") return { outcome: "uncertain", errorCode: "client_disconnected" };
  const status = outcome.response.status;
  if (outcome.uncertainAttempt || status === 408 || status >= 500) {
    return { outcome: "uncertain", errorCode: "provider_uncertain" };
  }
  return { outcome: "known_failed", errorCode: "provider_rejected" };
}

/**
 * Record whether any attempt behind this outcome may have been billed
 * without answering, so settlement can stay conservative (see recordTokens).
 */
export function markProviderOutcome(
  reservation: AiReservation | null,
  outcome: AiCallOutcome,
): void {
  if (reservation && outcome.kind === "response") {
    reservation.attemptId = outcome.attemptId;
    if (outcome.uncertainAttempt) reservation.uncertainAttempt = true;
  }
}

/**
 * A handler failure before provider dispatch provably consumed nothing, so
 * it releases as known_failed; once dispatch may have happened, the outcome
 * is uncertain and the hold is kept.
 */
export function handlerFailureOutcome(
  providerDispatched: boolean,
): { outcome: "known_failed" | "uncertain"; errorCode: string } {
  return providerDispatched
    ? { outcome: "uncertain", errorCode: "handler_failed" }
    : { outcome: "known_failed", errorCode: "handler_failed_pre_dispatch" };
}

export async function releaseHandlerFailure(
  reservation: AiReservation | null,
  providerDispatched: boolean,
): Promise<void> {
  const failure = handlerFailureOutcome(providerDispatched);
  await releaseReservation(reservation, failure.outcome, failure.errorCode);
}

export async function releaseProviderFailure(
  reservation: AiReservation | null,
  outcome: AiCallOutcome,
): Promise<void> {
  const failure = providerFailureOutcome(outcome);
  await releaseReservation(reservation, failure.outcome, failure.errorCode);
}

export async function releaseReservation(
  reservation: AiReservation | null,
  outcome: "known_failed" | "uncertain",
  errorCode: string,
): Promise<void> {
  if (!reservation?.reservationId) return;
  const result = await accountingRpc("release_ai_operation", {
    p_reservation_id: reservation.reservationId,
    p_user_id: reservation.userId,
    p_outcome: outcome,
    p_error_code: errorCode,
  });
  if (result === null) {
    console.error(`release_ai_operation unresolved ${reservation.kind}: ${outcome}/${errorCode}`);
  }
}

/**
 * Số token của một response, nếu nhà cung cấp có nói.
 *
 * Chuẩn OpenAI đặt nó ở `usage.total_tokens`. Không phải bên nào cũng gửi, và
 * một bên không gửi thì lượt đó không tính tiền được — đó là mất mát về phía
 * mình, không phải về phía người dùng, nên nó im lặng trả 0.
 */
/**
 * Đối số của tool call mà chỗ gọi đã ÉP model phải gọi — hoặc `null`.
 *
 * ── lỗi nó sửa, và vì sao nó im lặng ──
 *
 * Bốn function gửi `tool_choice: {type:"function", function:{name}}`, tức bắt
 * model gọi đúng một hàm. Khi điều đó KHÔNG xảy ra — model trả văn xuôi, hoặc
 * nhà cung cấp bỏ qua tham số ép — bốn chỗ gọi từng làm cùng một việc:
 *
 *     let suggestions = [];
 *     if (toolCall?.function?.arguments) { …parse… }
 *     // rồi trả về HTTP 200 với danh sách rỗng
 *
 * Người dùng thấy một tính năng không có gì trong đó, không có lỗi nào, và
 * `ai_usage` đã ghi token cho lượt gọi ấy. `ai-weekly-review` còn tệ hơn: nó
 * trả về `{ summary:"", score:0, … }` — một con số 0 về tuần của người dùng mà
 * model chưa từng nói.
 *
 * Đó chính là chế độ hỏng mà một nhà cung cấp mới dễ gây ra nhất: HTTP 200,
 * thân hợp lệ, chỉ thiếu đúng thứ mình cần. Nên chỗ này biến nó thành một câu
 * trả lời rõ ràng thay vì một khoảng trống.
 *
 * ── ba lần từ chối, và một lần KHÔNG từ chối ──
 *
 * `null` khi: không có tool call; tên hàm khác tên đã ép; hoặc `arguments`
 * không parse ra một object.
 *
 * KHÔNG `null` khi danh sách bên trong rỗng. "Không có gợi ý nào cho hôm nay"
 * là một câu trả lời thật của model, khác hẳn với "model chưa bao giờ trả lời".
 * Gộp hai thứ đó lại là dựng lại đúng cái mù mà hàm này sinh ra để bỏ.
 *
 * ── vì sao không tự chuyển sang nhà cung cấp khác ──
 *
 * Vì `callAI` chọn nhà cung cấp TRƯỚC khi có thân phản hồi, và để nó đọc thân
 * thì phải tiêu mất dòng stream của `ai-coach`. Một tool call thiếu cũng thường
 * là chuyện của MODEL chứ không phải của nhà cung cấp, nên thử lại cùng một
 * yêu cầu ở bên thứ hai là tiêu hai lượt gọi cho cùng một câu trả lời — đúng
 * điều `providerFault` đã từ chối làm với 400/422.
 */
export function toolArgs(payload: unknown, name: string): Record<string, unknown> | null {
  const fn = (payload as {
    choices?: { message?: { tool_calls?: { function?: { name?: unknown; arguments?: unknown } }[] } }[];
  })?.choices?.[0]?.message?.tool_calls?.[0]?.function;
  if (!fn || typeof fn.arguments !== "string") return null;
  if (typeof fn.name === "string" && fn.name !== name) return null;
  try {
    const parsed = JSON.parse(fn.arguments);
    if (!parsed || typeof parsed !== "object" || Array.isArray(parsed)) return null;
    return parsed as Record<string, unknown>;
  } catch {
    return null;
  }
}

export function tokensOf(payload: unknown): number {
  const u = (payload as { usage?: { total_tokens?: unknown } })?.usage;
  const n = Number(u?.total_tokens);
  return Number.isFinite(n) && n > 0 ? n : 0;
}

export function usageOf(payload: unknown): ProviderUsageEvidence {
  const u = (payload as {
    usage?: { prompt_tokens?: unknown; completion_tokens?: unknown; total_tokens?: unknown };
  })?.usage;
  const value = (raw: unknown) => {
    const n = Number(raw);
    return Number.isFinite(n) && n >= 0 ? Math.round(n) : null;
  };
  return {
    promptTokens: value(u?.prompt_tokens),
    completionTokens: value(u?.completion_tokens),
    totalTokens: value(u?.total_tokens),
  };
}

/**
 * Thân của một câu trả lời AI, ĐÃ GHI SỔ — hoặc `null` nếu nó không phải JSON.
 *
 * ── hai dòng giống hệt nhau ở năm chỗ, và chỗ hở giữa chúng ──
 *
 * Năm function không-stream đều viết đúng cặp này:
 *
 *     const data = await response.json();
 *     await recordTokens(supabase, kind, tokensOf(data), reservation);
 *
 * Đọc trước, ghi sổ sau. Thứ tự ấy đúng — không đọc thì không biết số — nhưng
 * nó để hở đúng một trường hợp: `res.json()` NÉM. Một bên trả 200 kèm một
 * trang HTML của proxy, một `Content-Type: text/plain`, một thân rỗng — cả ba
 * đều là 200 hợp lệ với một thân không parse được, và cả ba đều nhảy thẳng ra
 * `catch` ngoài cùng, TRƯỚC dòng ghi sổ.
 *
 * Kết quả là đúng cái mà Phase 3 vừa bịt ở chỗ khác: một lượt gọi AI đã được
 * nhà cung cấp phục vụ, đã tính tiền ở phía họ, và `ai_usage` không có một
 * dòng nào — lần này còn không có cả dòng `UNMETERED`, vì `recordTokens` chưa
 * kịp chạy. Nó chỉ hiện ra là `ai_failed`, thứ trông y hệt một lỗi mạng.
 *
 * ── vì sao gộp lại thay vì thêm một `try` ở mỗi chỗ ──
 *
 * Vì cái hở này sinh ra từ việc HAI bước rời nhau, nên bịt nó bằng cách thêm
 * bước thứ ba ở năm chỗ là để nguyên nguyên nhân. Gộp lại thì không còn cách
 * nào đọc được thân mà bỏ qua sổ: một lời gọi, và sổ đã ghi khi nó trả về.
 *
 * `null` thay vì ném: chỗ gọi đã có sẵn một câu trả lời cho "model không trả
 * lời được" (`ai_incomplete` 502, xem `toolArgs`), và một thân không đọc được
 * chính là trường hợp ấy — chỉ là hỏng sớm hơn một bậc.
 */
export async function aiPayload(
  supabase: SupabaseClient,
  kind: string,
  res: Response,
  reservation: AiReservation,
): Promise<unknown | null> {
  let data: unknown;
  try {
    data = await readResponseJsonCapped(res);
  } catch (e) {
    /* Ghi 0 để `recordTokens` nói câu UNMETERED của nó — lượt này đã tiêu tiền
       và không đếm được, và đó là thứ phải đọc thấy trong log. */
    await recordTokens(supabase, kind, 0, reservation);
    console.error(`ai body not json ${kind}`, res.status, res.headers.get("content-type"), e);
    return null;
  }
  await recordTokens(supabase, kind, tokensOf(data), reservation, usageOf(data));
  return data;
}

/**
 * Đọc con số token ra khỏi một dòng SSE, ở nền.
 *
 * ── vì sao nó không được `await` ──
 *
 * Người dùng đã có câu trả lời của họ; phép ghi sổ này chạy sau. Bắt response
 * chờ nó là bắt người ta chờ một việc không liên quan đến thứ họ hỏi.
 *
 * ── vì sao nó nuốt mọi lỗi ──
 *
 * Cùng lý do với `recordTokens`: tiền đã tiêu rồi. Một dòng đứt giữa chừng, một
 * chunk không parse được, một `usage` không bao giờ tới — tất cả đều nghĩa là
 * mình không tính được lượt đó, và mình chịu. Không cái nào là lý do để làm
 * hỏng một câu trả lời đã thành công.
 *
 * Chỉ giữ số CUỐI CÙNG đọc được: chuẩn OpenAI gửi `usage` một lần ở chunk cuối,
 * nhưng một bên khác có thể gửi tổng luỹ tiến qua từng chunk, và trong cả hai
 * cách thì con số cuối là con số đúng.
 */
export interface MeterStreamOptions {
  /** Client disconnect: cancels metering and marks the hold uncertain. */
  signal?: AbortSignal;
  /** Test seams; production settles/releases through the accounting RPCs. */
  onSettle?: (tokens: number) => Promise<void>;
  onUncertain?: (errorCode: string) => Promise<void>;
}

/**
 * Keep background accounting alive past the response on Supabase Edge
 * Runtime. Without `waitUntil` the isolate may be frozen/recycled once the
 * client stream ends, losing the settle/release RPC and stranding the
 * reservation until expiry reconciliation. Outside Edge Runtime (local
 * Deno/Node harnesses) there is no such registry, so this is a no-op and the
 * promise simply runs to completion in-process.
 */
export function waitUntilBackground(
  promise: Promise<unknown>,
  runtime?: { waitUntil?: (p: Promise<unknown>) => void },
): void {
  const rt = runtime ??
    (globalThis as { EdgeRuntime?: { waitUntil?: (p: Promise<unknown>) => void } })
      .EdgeRuntime;
  try {
    rt?.waitUntil?.(promise);
  } catch (e) {
    console.error("EdgeRuntime.waitUntil failed", e);
  }
}

export function meterStream(
  supabase: SupabaseClient,
  kind: string,
  stream: ReadableStream<Uint8Array>,
  reservation: AiReservation,
  opts: MeterStreamOptions = {},
): Promise<void> {
  return (async () => {
    const settle = opts.onSettle ??
      ((tokens: number) => recordTokens(supabase, kind, tokens, reservation));
    const uncertain = opts.onUncertain ??
      (async (errorCode: string) => {
        await recordAttemptEvidence(reservation, reservation.attemptId, {
          dispatchState: "unknown",
          errorCategory: errorCode,
        });
        await releaseReservation(reservation, "uncertain", errorCode);
      });
    const reader = stream.getReader();
    const decoder = new TextDecoder();
    let buffer = "";
    let total = 0;
    let seenBytes = 0;
    let completed = false;
    let failure: string | null = null;
    const onAbort = () => {
      if (!completed) void reader.cancel().catch(() => {});
    };
    if (opts.signal?.aborted) failure = "client_disconnected";
    else opts.signal?.addEventListener("abort", onAbort, { once: true });
    try {
      for (;;) {
        if (failure) break;
        const { done, value } = await reader.read();
        if (done) {
          // A cancel (disconnect/abort) also resolves read() as done; only
          // an un-aborted done is a completed provider stream.
          if (opts.signal?.aborted) failure = "client_disconnected";
          else completed = true;
          break;
        }
        seenBytes += value.byteLength;
        // Output is bounded by max_tokens; the wire is bounded here. A stream
        // past the ceiling (or one endless SSE line) is abandoned for
        // metering instead of buffered without limit — and its partial
        // usage is never settled as if it were the whole bill.
        if (seenBytes > 1024 * 1024 || buffer.length > 64 * 1024) {
          console.error(`meterStream ${kind} exceeded stream cap`);
          failure = "stream_cap_exceeded";
          await reader.cancel().catch(() => {});
          break;
        }
        buffer += decoder.decode(value, { stream: true });
        const lines = buffer.split("\n");
        buffer = lines.pop() ?? "";
        if (buffer.length > 64 * 1024) {
          console.error(`meterStream ${kind} exceeded line cap`);
          failure = "stream_cap_exceeded";
          await reader.cancel().catch(() => {});
          break;
        }
        if (lines.some((line) => line.length > 64 * 1024)) {
          console.error(`meterStream ${kind} exceeded line cap`);
          failure = "stream_cap_exceeded";
          await reader.cancel().catch(() => {});
          break;
        }
        for (const line of lines) {
          if (!line.startsWith("data: ")) continue;
          const body = line.slice(6).trim();
          if (body === "[DONE]") continue;
          try {
            const n = tokensOf(JSON.parse(body));
            if (n > 0) total = n;
          } catch {
            /* Một chunk không parse được là một chunk, không phải một lỗi. */
          }
        }
      }
    } catch (e) {
      console.error(`meterStream ${kind}`, e);
      failure = opts.signal?.aborted ? "client_disconnected" : "stream_error";
    } finally {
      opts.signal?.removeEventListener("abort", onAbort);
      try {
        reader.releaseLock();
      } catch { /* already released by cancel */ }
    }
    if (completed && buffer.startsWith("data: ")) {
      // Final usage line without a trailing newline.
      try {
        const n = tokensOf(JSON.parse(buffer.slice(6).trim()));
        if (n > 0) total = n;
      } catch { /* not a usage chunk */ }
    }
    if (!completed) {
      /* Disconnect, cap, or a broken stream: the provider may have billed
         an amount this reader never saw (usage arrives in the final
         chunk). Keep the full hold as uncertain/anomaly — settling the
         partial total, or releasing as known_failed, would refund money
         that may already have been spent. */
      await uncertain(failure ?? "stream_error");
      return;
    }
    /* `total === 0` nghĩa là dòng đã chảy hết mà chưa từng có chunk `usage`.
       Đó KHÔNG phải "cuộc trò chuyện này không tốn gì" — xem `recordTokens`.
       Gọi nó với 0 để đúng một chỗ nói ra câu ấy, thay vì hai chỗ. */
    await settle(total);
  })();
}

/** Legacy quota-only path retired by Phase D.2-A; use aiGate reservations. */
export async function claimCall(_supabase: SupabaseClient, _kind: string): Promise<boolean> {
  return false;
}

/**
 * A calendar date the caller sent, or `null` if they did not send a usable one.
 *
 * ── the same bug, in two functions that did not get the fix ──
 *
 * `ai-weekly-review` learned this the hard way: `week_start` was taken on trust
 * and handed to `new Date()`, and anything that is not a date makes an Invalid
 * Date whose `toISOString()` throws — a 500, **with the quota already claimed**.
 * It got a regex. `ai-coach` has one of its own. `ai-meal-suggest` and
 * `ai-smart-nudges` were left as `date ?? new Date()...`, and nudges does the
 * identical arithmetic:
 *
 *     date: "not-a-date"  →  RangeError: Invalid time value
 *                         →  HTTP 500, claim_ai_call already counted 1
 *
 * Measured by driving the real handler. So the check lives here now, once,
 * rather than as a fourth hand-written regex — a rule kept at the call sites is
 * a rule the next call site does not know about.
 *
 * `null` rather than a throw: an older client may send no date at all, and the
 * server's own UTC day is the established fallback for that. An unusable date
 * is the same situation as an absent one.
 */
export function localDate(value: unknown): string | null {
  if (typeof value !== "string" || !/^\d{4}-\d{2}-\d{2}$/.test(value)) return null;
  /*
    The shape is not enough: `9999-99-99` matches it and is not a day, and
    `Date.parse` alone is not enough either — it rolls `2026-02-30` over
    into 2 March instead of rejecting it, so the round-trip must land back
    on the same day.
  */
  const parsed = new Date(`${value}T00:00:00Z`);
  return Number.isNaN(parsed.getTime()) ||
      parsed.toISOString().slice(0, 10) !== value
    ? null
    : value;
}

/**
 * One of a known set, or `null`.
 *
 * For request fields whose values the app itself chooses. `meal_type` is the
 * one that needed it: it was copied straight from the body into the prompt with
 * no length limit and no domain, so a 200,000-character `meal_type` produced a
 * **202,240-character** request to a paid gateway — measured — for one unit of
 * a quota that counts calls, not size. The client only ever sends one of seven
 * words, so a list is a tighter and more honest bound than a length cap.
 */
export function oneOf<T extends string>(value: unknown, allowed: readonly T[]): T | null {
  return typeof value === "string" && (allowed as readonly string[]).includes(value)
    ? (value as T)
    : null;
}

/**
 * Whether an admin has paused this AI feature (`ai_feature_paused`, service
 * role). Fails OPEN: an unreadable switch table (migration not applied yet,
 * database hiccup) must not take every AI feature offline — this is a safety
 * valve, while quota and credits stay enforced by `reserve_ai_operation`.
 * `rpc` is injectable for tests.
 *
 * Admin đã tắt tạm tính năng này chưa. Đọc hỏng thì coi như đang bật.
 */
export async function featurePaused(
  kind: string,
  rpc: (fn: string, args: Record<string, unknown>) => PromiseLike<{ data: unknown; error: unknown }> =
    (fn, args) => serviceClient().rpc(fn, args),
): Promise<boolean> {
  try {
    const { data, error } = await rpc("ai_feature_paused", { p_kind: kind });
    if (error) {
      console.error(`ai_feature_paused ${kind} failed — treating as on`);
      return false;
    }
    return data === true;
  } catch {
    console.error(`ai_feature_paused ${kind} threw — treating as on`);
    return false;
  }
}

/**
 * The reply while an admin has paused this AI feature: 503 with a machine code,
 * so the app says "paused" rather than "overloaded" (Kiệt 24/10).
 */
export const featurePausedResponse = () =>
  new Response(JSON.stringify({ error: "Tính năng AI này đang tạm dừng.", code: "feature_paused" }), {
    status: 503,
    headers: { ...corsHeaders, "Content-Type": "application/json", "Retry-After": "600" },
  });

/** The reply for a caller who has used the day up. */
export const quotaExceeded = () =>
  json({ error: "Đã dùng hết lượt AI hôm nay. Vui lòng thử lại vào ngày mai." }, 429);
