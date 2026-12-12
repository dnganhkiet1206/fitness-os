/**
 * AI result recovery for duplicate operations.
 *
 * Since PR B an identical retry of a logical operation (same Idempotency-Key,
 * same payload) never dispatches a second time. When the first response was
 * lost on the wire the user had been charged but got nothing back. This
 * module keeps the final JSON response of the seven one-shot AI kinds for 24
 * hours, encrypted here with AES-256-GCM (the database stores only
 * ciphertext; the key lives in the `ASCND_RESULT_KEY` function secret), and
 * answers an identical retry with that same body: no provider call, no
 * quota, no credit movement. ai-coach (streamed) is excluded (D4).
 *
 * Everything here is best-effort. A missing key, an RPC error or a body that
 * does not decrypt degrades to the pre-existing 409 `duplicate_operation`;
 * storing never blocks or alters the response the first caller receives.
 *
 * Tiếng Việt: lưu câu trả lời AI đã mã hoá 24 giờ để lượt gửi trùng nhận lại
 * đúng kết quả. Lỗi ở bất cứ bước nào thì quay về 409 như trước, không bao giờ
 * chặn câu trả lời của lượt đầu.
 */

import { type AiReservation, corsHeaders, json, serviceClient } from "./guard.ts";

/** Kinds whose results are kept (D3). Must match the SQL CHECK list. */
export const RECOVERABLE_KINDS = [
  "scan-food",
  "ai-meal-suggest",
  "ai-weekly-review",
  "body-check",
  "ai-log-parse",
  "ai-smart-nudges",
  "ai-coach-memory",
] as const;

/** Plaintext cap: 96 KiB ciphertext column minus 12-byte IV and 16-byte tag. */
export const MAX_RESULT_BYTES = 98304 - 28;

export interface ResultKey {
  id: string;
  key: CryptoKey;
}

type Bytes = Uint8Array<ArrayBuffer>;
type RpcResult = { data: unknown; error: { message?: string } | null };

export interface ResultStoreDeps {
  /** Encryption key, or null when the secret is not configured. */
  key?: () => Promise<ResultKey | null>;
  rpc?: (name: string, args: Record<string, unknown>) => Promise<RpcResult>;
}

let cachedKey: Promise<ResultKey | null> | undefined;

/**
 * Reads `ASCND_RESULT_KEY` (base64 of 32 random bytes) and the optional
 * `ASCND_RESULT_KEY_ID` (default `k1`). Anything malformed means "no key",
 * which turns the feature off rather than failing a request.
 */
export async function importResultKey(raw: string | undefined, id: string | undefined): Promise<ResultKey | null> {
  if (!raw) return null;
  const keyId = id?.trim() || "k1";
  if (!/^[A-Za-z0-9._-]{1,32}$/.test(keyId)) return null;
  let bytes: Bytes;
  try {
    bytes = Uint8Array.from(atob(raw.trim()), (c) => c.charCodeAt(0));
  } catch {
    return null;
  }
  if (bytes.length !== 32) return null;
  const key = await crypto.subtle.importKey("raw", bytes, "AES-GCM", false, ["encrypt", "decrypt"]);
  return { id: keyId, key };
}

function envKey(): Promise<ResultKey | null> {
  cachedKey ??= (async () => {
    try {
      return await importResultKey(Deno.env.get("ASCND_RESULT_KEY"), Deno.env.get("ASCND_RESULT_KEY_ID"));
    } catch {
      return null;
    }
  })();
  return cachedKey;
}

async function defaultRpc(name: string, args: Record<string, unknown>): Promise<RpcResult> {
  try {
    const { data, error } = await serviceClient().rpc(name, args);
    return { data, error };
  } catch (e) {
    return { data: null, error: { message: e instanceof Error ? e.message : String(e) } };
  }
}

const toHex = (bytes: Uint8Array) => [...bytes].map((b) => b.toString(16).padStart(2, "0")).join("");

function fromByteaHex(value: unknown): Bytes | null {
  if (typeof value !== "string" || !/^\\x([0-9a-f]{2})*$/i.test(value)) return null;
  const hex = value.slice(2);
  const out = new Uint8Array(hex.length / 2);
  for (let i = 0; i < out.length; i++) out[i] = parseInt(hex.slice(i * 2, i * 2 + 2), 16);
  return out;
}

async function sha256Hex(bytes: Bytes): Promise<string> {
  return toHex(new Uint8Array(await crypto.subtle.digest("SHA-256", bytes)));
}

/** Binds a ciphertext to its reservation so a row can never be replayed for another one. */
function aad(reservation: AiReservation): Bytes {
  return new TextEncoder().encode(`ascnd-result/v1\n${reservation.userId}\n${reservation.reservationId}\n${reservation.kind}`);
}

export async function sealResult(key: ResultKey, reservation: AiReservation, plaintext: Bytes): Promise<Bytes> {
  const iv = crypto.getRandomValues(new Uint8Array(12));
  const sealed = new Uint8Array(
    await crypto.subtle.encrypt({ name: "AES-GCM", iv, additionalData: aad(reservation) }, key.key, plaintext),
  );
  const out = new Uint8Array(iv.length + sealed.length);
  out.set(iv);
  out.set(sealed, iv.length);
  return out;
}

export async function openResult(key: ResultKey, reservation: AiReservation, sealed: Bytes): Promise<Bytes | null> {
  if (sealed.length < 29) return null;
  try {
    return new Uint8Array(
      await crypto.subtle.decrypt(
        { name: "AES-GCM", iv: sealed.slice(0, 12), additionalData: aad(reservation) },
        key.key,
        sealed.slice(12),
      ),
    );
  } catch {
    return null;
  }
}

const recoverable = (kind: string) => (RECOVERABLE_KINDS as readonly string[]).includes(kind);

/**
 * Keeps a successful response for later replay, then returns it unchanged.
 * Only a 200 JSON body of a reserved (ok / overage) recoverable operation is
 * kept; every failure is logged and swallowed.
 */
export async function keepResult(
  reservation: AiReservation | null,
  response: Response,
  deps: ResultStoreDeps = {},
): Promise<Response> {
  try {
    if (!reservation?.reservationId || (reservation.status !== "ok" && reservation.status !== "overage")) return response;
    if (!recoverable(reservation.kind) || response.status !== 200) return response;
    if (!(response.headers.get("Content-Type") ?? "").includes("application/json")) return response;
    const key = await (deps.key ?? envKey)();
    if (!key) return response;
    const body = new Uint8Array(await response.clone().arrayBuffer());
    if (body.length === 0 || body.length > MAX_RESULT_BYTES) return response;
    const sealed = await sealResult(key, reservation, body);
    const { data, error } = await (deps.rpc ?? defaultRpc)("store_ai_operation_result", {
      p_reservation_id: reservation.reservationId,
      p_user_id: reservation.userId,
      p_body_ciphertext: `\\x${toHex(sealed)}`,
      p_body_sha256: await sha256Hex(body),
      p_key_id: key.id,
    });
    if (error || (data !== "stored" && data !== "exists")) {
      console.error(`store_ai_operation_result ${reservation.kind}: ${error?.message ?? String(data)}`);
    }
  } catch (e) {
    console.error("keepResult failed", e);
  }
  return response;
}

/** The pre-recovery answer for a duplicate or conflicting operation. */
export const duplicateOperation = () => json({ error: "duplicate_operation" }, 409);

/**
 * Answer for a gate that returned `duplicate` or `conflict`.
 *
 * - conflict (same key, other payload): 409 `duplicate_operation`, as before.
 * - duplicate with a stored, decryptable result: 200 with the original body
 *   and `Idempotent-Replay: true`.
 * - duplicate whose first call is still running: 409
 *   `operation_in_progress` with `Retry-After`, so the app can wait and retry
 *   the same operation instead of starting a new one.
 * - anything else: 409 `duplicate_operation`.
 */
export async function duplicateResponse(reservation: AiReservation, deps: ResultStoreDeps = {}): Promise<Response> {
  if (reservation.status !== "duplicate" || !reservation.reservationId || !recoverable(reservation.kind)) {
    return duplicateOperation();
  }
  try {
    const { data, error } = await (deps.rpc ?? defaultRpc)("fetch_ai_operation_result", {
      p_user_id: reservation.userId,
      p_reservation_id: reservation.reservationId,
    });
    const row = Array.isArray(data) ? data[0] : data;
    if (error || !row || typeof row !== "object") return duplicateOperation();
    const r = row as Record<string, unknown>;
    if (r.state === "in_progress") {
      return new Response(JSON.stringify({ error: "operation_in_progress" }), {
        status: 409,
        headers: { ...corsHeaders, "Content-Type": "application/json", "Retry-After": "5" },
      });
    }
    if (r.state !== "ready") return duplicateOperation();
    const key = await (deps.key ?? envKey)();
    const sealed = fromByteaHex(r.body_ciphertext);
    if (!key || !sealed || r.key_id !== key.id) return duplicateOperation();
    const body = await openResult(key, reservation, sealed);
    if (!body || (await sha256Hex(body)) !== r.body_sha256) {
      console.error(`stored result for ${reservation.kind} failed integrity check`);
      return duplicateOperation();
    }
    return new Response(body, {
      status: 200,
      headers: { ...corsHeaders, "Content-Type": "application/json", "Idempotent-Replay": "true" },
    });
  } catch (e) {
    console.error("duplicateResponse failed", e);
    return duplicateOperation();
  }
}
