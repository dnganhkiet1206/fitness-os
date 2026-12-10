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
});

Deno.test("no provider configured: known_failed (nothing was dispatched)", () => {
  assertEquals(providerFailureOutcome({ kind: "no_provider" }), {
    outcome: "known_failed",
    errorCode: "provider_unavailable",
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
