import { assert, assertEquals } from "https://deno.land/std@0.168.0/testing/asserts.ts";
import type { AiReservation } from "./guard.ts";
import { duplicateResponse, importResultKey, keepResult, MAX_RESULT_BYTES, type ResultKey } from "./result_store.ts";

/**
 * AI result recovery (D1–D5, 2026-12-12): an identical retry gets the kept
 * result back, everything else degrades to the old 409, and storing never
 * changes the first response.
 */

const KEY_B64 = btoa(String.fromCharCode(...new Uint8Array(32).map((_, i) => i + 1)));

const reservation = (over: Partial<AiReservation> = {}): AiReservation => ({
  status: "ok",
  reservationId: "11111111-1111-4111-8111-111111111111",
  userId: "22222222-2222-4222-8222-222222222222",
  kind: "ai-meal-suggest",
  overage: false,
  reservedTokens: 100,
  uncertainAttempt: false,
  ...over,
});

const jsonResponse = (body: unknown, status = 200) =>
  new Response(JSON.stringify(body), { status, headers: { "Content-Type": "application/json" } });

/** In-memory stand-in for the two RPCs, keyed by reservation id. */
function fakeDb(reservationState: "reserved" | "settled" = "settled") {
  const rows = new Map<string, Record<string, unknown>>();
  const calls: string[] = [];
  const rpc = (name: string, args: Record<string, unknown>) => {
    calls.push(name);
    if (name === "store_ai_operation_result") {
      const id = String(args.p_reservation_id);
      if (rows.has(id)) return Promise.resolve({ data: "exists", error: null });
      rows.set(id, {
        user: args.p_user_id,
        body_ciphertext: args.p_body_ciphertext,
        body_sha256: args.p_body_sha256,
        key_id: args.p_key_id,
      });
      return Promise.resolve({ data: "stored", error: null });
    }
    if (name === "fetch_ai_operation_result") {
      const row = rows.get(String(args.p_reservation_id));
      if (row && row.user === args.p_user_id) return Promise.resolve({ data: [{ state: "ready", ...row }], error: null });
      return Promise.resolve({
        data: [{ state: reservationState === "reserved" ? "in_progress" : "gone" }],
        error: null,
      });
    }
    return Promise.resolve({ data: null, error: { message: "unknown rpc" } });
  };
  return { rows, calls, rpc };
}

async function key(id = "k1"): Promise<ResultKey> {
  return (await importResultKey(KEY_B64, id))!;
}

Deno.test("key: only base64 of exactly 32 bytes with a safe id", async () => {
  assert(await importResultKey(KEY_B64, undefined));
  assertEquals(await importResultKey(undefined, "k1"), null);
  assertEquals(await importResultKey(btoa("short"), "k1"), null);
  assertEquals(await importResultKey("%%%not base64", "k1"), null);
  assertEquals(await importResultKey(KEY_B64, "bad id!"), null);
});

Deno.test("kept result replays byte-for-byte on an identical retry", async () => {
  const db = fakeDb();
  const k = await key();
  const deps = { key: () => Promise.resolve(k), rpc: db.rpc };
  const first = await keepResult(reservation(), jsonResponse({ suggestions: [{ name: "Phở" }] }), deps);
  assertEquals(await first.json(), { suggestions: [{ name: "Phở" }] }, "first response unchanged");

  const stored = db.rows.get(reservation().reservationId!)!;
  const plainHex = [...new TextEncoder().encode("suggestions")].map((b) => b.toString(16).padStart(2, "0")).join("");
  assert(!String(stored.body_ciphertext).includes(plainHex), "database never sees plaintext");
  assert(String(stored.body_ciphertext).startsWith("\\x"));

  const replay = await duplicateResponse(reservation({ status: "duplicate" }), deps);
  assertEquals(replay.status, 200);
  assertEquals(replay.headers.get("Idempotent-Replay"), "true");
  assertEquals(await replay.json(), { suggestions: [{ name: "Phở" }] });
});

Deno.test("first write wins; a second keep does not overwrite", async () => {
  const db = fakeDb();
  const deps = { key: () => key(), rpc: db.rpc };
  await keepResult(reservation(), jsonResponse({ n: 1 }), deps);
  await keepResult(reservation(), jsonResponse({ n: 2 }), deps);
  const replay = await duplicateResponse(reservation({ status: "duplicate" }), deps);
  assertEquals(await replay.json(), { n: 1 });
});

Deno.test("not kept: error status, non-JSON, oversize, excluded kind, non-reserved gate, no key", async () => {
  const cases: [AiReservation, Response, (() => Promise<ResultKey | null>) | undefined][] = [
    [reservation(), jsonResponse({ error: "x" }, 502), undefined],
    [reservation(), new Response("plain", { headers: { "Content-Type": "text/plain" } }), undefined],
    [reservation(), jsonResponse({ big: "x".repeat(MAX_RESULT_BYTES) }), undefined],
    [reservation({ kind: "ai-coach" }), jsonResponse({ ok: 1 }), undefined],
    [reservation({ status: "duplicate" }), jsonResponse({ ok: 1 }), undefined],
    [reservation({ reservationId: null }), jsonResponse({ ok: 1 }), undefined],
    [reservation(), jsonResponse({ ok: 1 }), () => Promise.resolve(null)],
  ];
  for (const [r, res, k] of cases) {
    const db = fakeDb();
    const out = await keepResult(r, res, { key: k ?? (() => key()), rpc: db.rpc });
    assertEquals(out, res, "response returned unchanged");
    assertEquals(db.calls, [], `nothing stored for ${r.kind}/${r.status}/${res.status}`);
  }
});

Deno.test("store failure never blocks the first response", async () => {
  const deps = {
    key: () => key(),
    rpc: () => Promise.reject(new Error("network down")),
  };
  const out = await keepResult(reservation(), jsonResponse({ ok: true }), deps);
  assertEquals(out.status, 200);
  assertEquals(await out.json(), { ok: true });
});

Deno.test("in-progress first call: 409 operation_in_progress with Retry-After", async () => {
  const db = fakeDb("reserved");
  const res = await duplicateResponse(reservation({ status: "duplicate" }), { key: () => key(), rpc: db.rpc });
  assertEquals(res.status, 409);
  assertEquals(res.headers.get("Retry-After"), "5");
  assertEquals(await res.json(), { error: "operation_in_progress" });
});

Deno.test("degrades to 409 duplicate_operation: conflict, gone, rpc error, wrong key, tamper, excluded kind", async () => {
  const k1 = await key("k1");
  const other = (await importResultKey(btoa(String.fromCharCode(...new Uint8Array(32).fill(9))), "k1"))!;
  const seed = async () => {
    const db = fakeDb();
    await keepResult(reservation(), jsonResponse({ ok: 1 }), { key: () => Promise.resolve(k1), rpc: db.rpc });
    return db;
  };
  const dup = reservation({ status: "duplicate" });
  const expect409 = async (res: Response, label: string) => {
    assertEquals(res.status, 409, label);
    assertEquals(await res.json(), { error: "duplicate_operation" }, label);
  };

  const db = await seed();
  await expect409(await duplicateResponse(reservation({ status: "conflict" }), { key: () => Promise.resolve(k1), rpc: db.rpc }), "conflict");
  assert(!db.calls.includes("fetch_ai_operation_result"), "conflict never reads a result");
  await expect409(await duplicateResponse(dup, { key: () => Promise.resolve(k1), rpc: fakeDb().rpc }), "gone");
  await expect409(
    await duplicateResponse(dup, { key: () => Promise.resolve(k1), rpc: () => Promise.resolve({ data: null, error: { message: "x" } }) }),
    "rpc error",
  );
  await expect409(await duplicateResponse(dup, { key: () => Promise.resolve(other), rpc: (await seed()).rpc }), "other key");
  await expect409(await duplicateResponse(dup, { key: () => Promise.resolve(null), rpc: (await seed()).rpc }), "no key");
  await expect409(await duplicateResponse(dup, { key: () => key("k2"), rpc: (await seed()).rpc }), "key id rotated");

  // Another user asking for the same reservation id: bound by AAD and by the RPC's user filter.
  await expect409(
    await duplicateResponse(reservation({ status: "duplicate", userId: "33333333-3333-4333-8333-333333333333" }), {
      key: () => Promise.resolve(k1),
      rpc: (await seed()).rpc,
    }),
    "other user",
  );

  // Ciphertext flipped in storage.
  const tampered = await seed();
  const row = tampered.rows.get(dup.reservationId!)!;
  const hex = String(row.body_ciphertext);
  row.body_ciphertext = hex.slice(0, -2) + (hex.endsWith("00") ? "01" : "00");
  await expect409(await duplicateResponse(dup, { key: () => Promise.resolve(k1), rpc: tampered.rpc }), "tampered");

  // Ciphertext moved to another reservation id: AAD mismatch.
  const moved = await seed();
  moved.rows.set("44444444-4444-4444-8444-444444444444", moved.rows.get(dup.reservationId!)!);
  await expect409(
    await duplicateResponse(reservation({ status: "duplicate", reservationId: "44444444-4444-4444-8444-444444444444" }), {
      key: () => Promise.resolve(k1),
      rpc: moved.rpc,
    }),
    "moved row",
  );

  await expect409(await duplicateResponse(reservation({ status: "duplicate", kind: "ai-coach" }), { rpc: (await seed()).rpc }), "ai-coach");
});
