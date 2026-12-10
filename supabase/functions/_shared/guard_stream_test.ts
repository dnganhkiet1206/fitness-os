import { assertEquals } from "https://deno.land/std@0.168.0/testing/asserts.ts";
import { disconnectAwareStream } from "./caps.ts";
import {
  type AiReservation,
  meterStream,
  providerFailureOutcome,
  waitUntilBackground,
} from "./guard.ts";

/**
 * Residual server lifecycle: coach metering must survive the response
 * (EdgeRuntime.waitUntil), and a client disconnect must abort/cancel and
 * hold the reservation uncertain — never settle a partial stream as the
 * full bill, and never refund it as known_failed.
 */

const reservation: AiReservation = {
  status: "overage",
  reservationId: "r1",
  userId: "u1",
  kind: "ai-coach",
  overage: true,
  reservedTokens: 32768,
  uncertainAttempt: false,
};
// deno-lint-ignore no-explicit-any
const fakeSupabase = {} as any;
const enc = new TextEncoder();
const sse = (obj: unknown) => enc.encode(`data: ${JSON.stringify(obj)}\n\n`);

function fakeStream(chunks: Uint8Array[], hangAfter = false) {
  let i = 0;
  let cancelled = false;
  const stream = new ReadableStream<Uint8Array>({
    pull(controller) {
      if (i < chunks.length) controller.enqueue(chunks[i++]);
      else if (!hangAfter) controller.close();
      // hangAfter: never enqueue/close again — a provider still generating.
    },
    cancel() {
      cancelled = true;
    },
  });
  return { stream, wasCancelled: () => cancelled };
}

function recorder() {
  const settled: number[] = [];
  const uncertain: string[] = [];
  return {
    settled,
    uncertain,
    opts: {
      onSettle: (tokens: number) => {
        settled.push(tokens);
        return Promise.resolve();
      },
      onUncertain: (code: string) => {
        uncertain.push(code);
        return Promise.resolve();
      },
    },
  };
}

Deno.test("completed stream settles final usage exactly once", async () => {
  const rec = recorder();
  const { stream } = fakeStream([
    sse({ choices: [{ delta: { content: "hi" } }] }),
    sse({ usage: { total_tokens: 1234 } }),
    enc.encode("data: [DONE]\n\n"),
  ]);
  await meterStream(fakeSupabase, "ai-coach", stream, reservation, rec.opts);
  assertEquals(rec.settled, [1234]);
  assertEquals(rec.uncertain, []);
});

Deno.test("client disconnect cancels meter and marks uncertain, not full settle", async () => {
  const rec = recorder();
  const ctrl = new AbortController();
  // Usage chunk already seen, then the stream hangs and the client leaves:
  // partial knowledge must not become a settlement.
  const { stream, wasCancelled } = fakeStream(
    [sse({ usage: { total_tokens: 999 } })],
    true,
  );
  const metering = meterStream(fakeSupabase, "ai-coach", stream, reservation, {
    ...rec.opts,
    signal: ctrl.signal,
  });
  await new Promise((r) => setTimeout(r, 10));
  ctrl.abort();
  await metering;
  assertEquals(wasCancelled(), true);
  assertEquals(rec.settled, []);
  assertEquals(rec.uncertain, ["client_disconnected"]);
});

Deno.test("already-aborted signal marks uncertain without settling", async () => {
  const rec = recorder();
  const ctrl = new AbortController();
  ctrl.abort();
  const { stream } = fakeStream([sse({ usage: { total_tokens: 5 } })]);
  await meterStream(fakeSupabase, "ai-coach", stream, reservation, {
    ...rec.opts,
    signal: ctrl.signal,
  });
  assertEquals(rec.settled, []);
  assertEquals(rec.uncertain, ["client_disconnected"]);
});

Deno.test("stream cap marks uncertain instead of settling partial usage", async () => {
  const rec = recorder();
  const big = enc.encode(`data: ${"x".repeat(70 * 1024)}\n\n`);
  const { stream } = fakeStream([sse({ usage: { total_tokens: 7 } }), big]);
  await meterStream(fakeSupabase, "ai-coach", stream, reservation, rec.opts);
  assertEquals(rec.settled, []);
  assertEquals(rec.uncertain, ["stream_cap_exceeded"]);
});

Deno.test("broken stream marks uncertain", async () => {
  const rec = recorder();
  const stream = new ReadableStream<Uint8Array>({
    pull(controller) {
      controller.error(new Error("provider reset"));
    },
  });
  await meterStream(fakeSupabase, "ai-coach", stream, reservation, rec.opts);
  assertEquals(rec.settled, []);
  assertEquals(rec.uncertain, ["stream_error"]);
});

Deno.test("waitUntilBackground registers the metering promise", async () => {
  const registered: Promise<unknown>[] = [];
  const promise = Promise.resolve("done");
  waitUntilBackground(promise, {
    waitUntil: (p) => registered.push(p),
  });
  assertEquals(registered.length, 1);
  assertEquals(await registered[0], "done");
  // No runtime (local harness) is a no-op, not a throw.
  waitUntilBackground(Promise.resolve(), {});
});

Deno.test("disconnectAwareStream fires once on downstream cancel only", async () => {
  let disconnects = 0;
  const { stream, wasCancelled } = fakeStream([enc.encode("a")], true);
  const wrapped = disconnectAwareStream(stream, () => disconnects++);
  const reader = wrapped.getReader();
  await reader.read();
  await reader.cancel();
  assertEquals(disconnects, 1);
  assertEquals(wasCancelled(), true);

  let normal = 0;
  const done = fakeStream([enc.encode("b")]);
  const wrappedDone = disconnectAwareStream(done.stream, () => normal++);
  const text = await new Response(wrappedDone).text();
  assertEquals(text, "b");
  assertEquals(normal, 0);
});

Deno.test("aborted provider outcome is uncertain client_disconnected", () => {
  assertEquals(providerFailureOutcome({ kind: "aborted" }), {
    outcome: "uncertain",
    errorCode: "client_disconnected",
  });
});
