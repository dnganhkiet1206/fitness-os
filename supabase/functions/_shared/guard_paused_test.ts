import { assertEquals } from "https://deno.land/std@0.168.0/testing/asserts.ts";
import { featurePaused, featurePausedResponse } from "./guard.ts";

/**
 * AI feature switches (2026-12-14): `featurePaused` asks `ai_feature_paused`
 * and fails OPEN; a paused feature answers 503 `feature_paused`.
 */

Deno.test("paused only when the RPC says true", async () => {
  const calls: unknown[] = [];
  const rpc = (fn: string, args: Record<string, unknown>) => {
    calls.push([fn, args]);
    return Promise.resolve({ data: true, error: null });
  };
  assertEquals(await featurePaused("scan-food", rpc), true);
  assertEquals(calls, [["ai_feature_paused", { p_kind: "scan-food" }]]);
  assertEquals(await featurePaused("scan-food", () => Promise.resolve({ data: false, error: null })), false);
  assertEquals(await featurePaused("scan-food", () => Promise.resolve({ data: "true", error: null })), false);
});

Deno.test("an RPC error or throw leaves the feature on", async () => {
  assertEquals(await featurePaused("scan-food", () => Promise.resolve({ data: null, error: { message: "x" } })), false);
  assertEquals(await featurePaused("scan-food", () => Promise.reject(new Error("down"))), false);
});

Deno.test("the paused reply is 503 with a machine code and Retry-After", async () => {
  const r = featurePausedResponse();
  assertEquals(r.status, 503);
  assertEquals(r.headers.get("Retry-After"), "600");
  assertEquals((await r.json()).code, "feature_paused");
});
