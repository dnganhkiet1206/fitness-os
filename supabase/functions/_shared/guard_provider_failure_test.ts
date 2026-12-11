import { assertEquals } from "https://deno.land/std@0.168.0/testing/asserts.ts";
import { providerFailureOutcome } from "./guard.ts";
import type { AiCallOutcome } from "./ai.ts";

/**
 * Phase D.2-A review P1: a dispatched-but-unanswered provider attempt
 * (network failure / header timeout) may still be processed and billed, so
 * it must keep the reservation hold as uncertain — never release it as
 * known_failed the way a provably undispatched call does.
 */

const response = (status: number, uncertainAttempt = false): AiCallOutcome => ({
  kind: "response",
  response: new Response(null, { status }),
  uncertainAttempt,
  attemptId: "attempt-test",
});

Deno.test("no provider configured: known_failed (nothing was dispatched)", () => {
  assertEquals(providerFailureOutcome({ kind: "no_provider" }), {
    outcome: "known_failed",
    errorCode: "provider_unavailable",
  });
});

Deno.test("prompt too large: known_failed (nothing was dispatched)", () => {
  assertEquals(providerFailureOutcome({ kind: "too_large" }), {
    outcome: "known_failed",
    errorCode: "prompt_too_large",
  });
});

Deno.test("evidence unavailable: known_failed only before any uncertain dispatch", () => {
  assertEquals(providerFailureOutcome({ kind: "evidence_unavailable", uncertainAttempt: false }), {
    outcome: "known_failed",
    errorCode: "evidence_unavailable",
  });
  assertEquals(providerFailureOutcome({ kind: "evidence_unavailable", uncertainAttempt: true }), {
    outcome: "uncertain",
    errorCode: "provider_uncertain",
  });
});

Deno.test("unreachable/timeout: uncertain (provider may still bill)", () => {
  assertEquals(providerFailureOutcome({ kind: "unreachable" }), {
    outcome: "uncertain",
    errorCode: "provider_unreachable",
  });
});

Deno.test("definitive rejection: known_failed", () => {
  for (const status of [400, 401, 402, 403, 422, 429]) {
    assertEquals(providerFailureOutcome(response(status)).outcome, "known_failed", `status ${status}`);
  }
});

Deno.test("408 and 5xx: uncertain", () => {
  for (const status of [408, 500, 502, 503]) {
    assertEquals(providerFailureOutcome(response(status)).outcome, "uncertain", `status ${status}`);
  }
});

Deno.test("earlier uncertain attempt taints a later definitive rejection", () => {
  assertEquals(providerFailureOutcome(response(429, true)).outcome, "uncertain");
});

import {
  canonicalJson,
  handlerFailureOutcome,
  markProviderOutcome,
  payloadFingerprint,
  validIdempotencyKey,
  type AiReservation,
} from "./guard.ts";

Deno.test("fallback success after uncertain attempt taints the reservation", () => {
  const reservation: AiReservation = {
    status: "overage", reservationId: "r1", userId: "u1", kind: "ai-coach",
    overage: true, reservedTokens: 32768, uncertainAttempt: false,
  };
  markProviderOutcome(reservation, response(200, true));
  assertEquals(reservation.uncertainAttempt, true);
  const clean: AiReservation = { ...reservation, uncertainAttempt: false };
  markProviderOutcome(clean, response(200));
  assertEquals(clean.uncertainAttempt, false);
});

Deno.test("handler failure: pre-dispatch known_failed, dispatched uncertain", () => {
  assertEquals(handlerFailureOutcome(false).outcome, "known_failed");
  assertEquals(handlerFailureOutcome(true).outcome, "uncertain");
});

Deno.test("missing or malformed idempotency key is not invented", () => {
  assertEquals(validIdempotencyKey(new Request("https://x.test")), null);
  assertEquals(
    validIdempotencyKey(new Request("https://x.test", { headers: { "Idempotency-Key": "short" } })),
    null,
  );
  const key = "123e4567-e89b-12d3-a456-426614174000";
  assertEquals(
    validIdempotencyKey(new Request("https://x.test", { headers: { "Idempotency-Key": key } })),
    key,
  );
});

Deno.test("payload fingerprint is canonical and bound to kind + payload", async () => {
  assertEquals(canonicalJson({ b: [2, { d: 4, c: 3 }], a: 1 }), '{"a":1,"b":[2,{"c":3,"d":4}]}');
  const a = await payloadFingerprint("ai-coach", { b: 2, a: { y: 2, x: 1 } });
  const reordered = await payloadFingerprint("ai-coach", { a: { x: 1, y: 2 }, b: 2 });
  const changed = await payloadFingerprint("ai-coach", { a: { x: 1, y: 2 }, b: 3 });
  const otherKind = await payloadFingerprint("scan-food", { a: { x: 1, y: 2 }, b: 2 });
  assertEquals(a, reordered);
  assertEquals(/^[0-9a-f]{64}$/.test(a), true);
  assertEquals(a === changed, false);
  assertEquals(a === otherKind, false);
});
