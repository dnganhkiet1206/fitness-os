import { assert, assertEquals } from "https://deno.land/std@0.168.0/testing/asserts.ts";
import { callAI, type ProviderAttemptRecorder, type ProviderAttemptUpdate } from "./ai.ts";
import { providerFailureOutcome, recordTokens, usageOf, type AiReservation } from "./guard.ts";

const setProviders = (count = 1) => {
  Deno.env.set("ASCND_AI_URL", "https://provider.example/chat/completions");
  Deno.env.set("ASCND_AI_KEY", "test-key");
  Deno.env.set("ASCND_AI_MODEL", "model-a");
  if (count > 1) {
    Deno.env.set("ASCND_AI_URL_2", "https://fallback.example/chat/completions");
    Deno.env.set("ASCND_AI_KEY_2", "test-key-2");
    Deno.env.set("ASCND_AI_MODEL_2", "model-b");
  } else {
    Deno.env.delete("ASCND_AI_URL_2");
    Deno.env.delete("ASCND_AI_KEY_2");
  }
  Deno.env.delete("ASCND_AI_URL_3");
  Deno.env.delete("ASCND_AI_KEY_3");
};

Deno.test("evidence unavailable fails closed before provider dispatch", async () => {
  setProviders();
  const originalFetch = globalThis.fetch;
  let fetched = false;
  globalThis.fetch = (() => {
    fetched = true;
    return Promise.resolve(new Response("{}"));
  }) as typeof fetch;
  try {
    const recorder: ProviderAttemptRecorder = {
      begin: () => Promise.resolve(null),
      dispatching: () => Promise.resolve(true),
      finish: () => Promise.resolve(true),
    };
    const outcome = await callAI({ messages: [] }, { attemptRecorder: recorder });
    assertEquals(outcome, { kind: "evidence_unavailable", uncertainAttempt: false });
    assertEquals(fetched, false);
    assertEquals(providerFailureOutcome(outcome), {
      outcome: "known_failed",
      errorCode: "evidence_unavailable",
    });
  } finally {
    globalThis.fetch = originalFetch;
  }
});

Deno.test("attempt is persisted and dispatching before fetch, request id captured", async () => {
  setProviders();
  const originalFetch = globalThis.fetch;
  const events: string[] = [];
  const updates: ProviderAttemptUpdate[] = [];
  globalThis.fetch = (() => {
    events.push("fetch");
    return Promise.resolve(
      new Response("{}", { headers: { "x-request-id": "req-123" } }),
    );
  }) as typeof fetch;
  try {
    const recorder: ProviderAttemptRecorder = {
      begin: (evidence) => {
        events.push(`begin:${evidence.providerSlot}:${evidence.model}`);
        return Promise.resolve("attempt-1");
      },
      dispatching: () => {
        events.push("dispatching");
        return Promise.resolve(true);
      },
      finish: (_id, update) => {
        updates.push(update);
        return Promise.resolve(true);
      },
    };
    const outcome = await callAI({ messages: [] }, { attemptRecorder: recorder });
    assert(outcome.kind === "response");
    assertEquals(outcome.attemptId, "attempt-1");
    assertEquals(events, ["begin:1:model-a", "dispatching", "fetch"]);
    assertEquals(updates, [{
      dispatchState: "accepted",
      providerRequestId: "req-123",
      httpStatus: 200,
    }]);
  } finally {
    globalThis.fetch = originalFetch;
  }
});

Deno.test("uncertain fallback records both attempts and keeps accounting taint", async () => {
  setProviders(2);
  const originalFetch = globalThis.fetch;
  let calls = 0;
  const updates: Array<[string, ProviderAttemptUpdate]> = [];
  globalThis.fetch = (() => {
    calls++;
    return Promise.resolve(
      calls === 1
        ? new Response("busy", { status: 500, headers: { "request-id": "req-500" } })
        : new Response("{}", { headers: { "x-request-id": "req-ok" } }),
    );
  }) as typeof fetch;
  try {
    let n = 0;
    const recorder: ProviderAttemptRecorder = {
      begin: () => Promise.resolve(`attempt-${++n}`),
      dispatching: () => Promise.resolve(true),
      finish: (id, update) => {
        updates.push([id, update]);
        return Promise.resolve(true);
      },
    };
    const outcome = await callAI({ messages: [] }, { attemptRecorder: recorder });
    assert(outcome.kind === "response");
    assertEquals(outcome.uncertainAttempt, true);
    assertEquals(outcome.attemptId, "attempt-2");
    assertEquals(updates.map(([id, u]) => [id, u.dispatchState, u.providerRequestId]), [
      ["attempt-1", "unknown", "req-500"],
      ["attempt-2", "accepted", "req-ok"],
    ]);
  } finally {
    globalThis.fetch = originalFetch;
  }
});

Deno.test("usage evidence preserves prompt completion and total tokens", () => {
  assertEquals(
    usageOf({ usage: { prompt_tokens: 10, completion_tokens: 5, total_tokens: 15 } }),
    { promptTokens: 10, completionTokens: 5, totalTokens: 15 },
  );
  assertEquals(usageOf({}), { promptTokens: null, completionTokens: null, totalTokens: null });
});

Deno.test("provider identity is stable host/configured id, not slot order", async () => {
  setProviders(2);
  Deno.env.set("ASCND_AI_PROVIDER_ID", "primary-gemini");
  const labels: string[] = [];
  const originalFetch = globalThis.fetch;
  globalThis.fetch = (() => Promise.resolve(new Response("busy", { status: 500 }))) as typeof fetch;
  try {
    const recorder: ProviderAttemptRecorder = {
      begin: (e) => { labels.push(e.providerLabel); return Promise.resolve(`a-${labels.length}`); },
      dispatching: () => Promise.resolve(true),
      finish: () => Promise.resolve(true),
    };
    await callAI({ messages: [] }, { attemptRecorder: recorder });
    assertEquals(labels, ["primary-gemini", "fallback.example"]);
    assert(!labels.join(" ").includes("test-key"));
  } finally {
    globalThis.fetch = originalFetch;
    Deno.env.delete("ASCND_AI_PROVIDER_ID");
  }
});

Deno.test("unrecorded completed evidence blocks settlement and holds uncertain", async () => {
  for (const recorded of [false]) {
    const reservation = {
      reservationId: "r1", userId: "u1", kind: "ai-coach", attemptId: "a1",
      uncertainAttempt: false,
    } as AiReservation;
    let settles = 0;
    const releases: string[] = [];
    await recordTokens({} as never, "ai-coach", 15, reservation, undefined, {
      recordEvidence: () => Promise.resolve(recorded),
      settle: () => { settles++; return Promise.resolve("settled"); },
      release: (_r, outcome, code) => { releases.push(`${outcome}:${code}`); return Promise.resolve(); },
    });
    assertEquals(settles, 0);
    assertEquals(releases, ["uncertain:evidence_unresolved"]);
  }
});

Deno.test("recorded completed evidence allows settlement exactly once", async () => {
  const reservation = {
    reservationId: "r1", userId: "u1", kind: "ai-coach", attemptId: "a1",
    uncertainAttempt: false,
  } as AiReservation;
  let settles = 0;
  await recordTokens({} as never, "ai-coach", 15, reservation, undefined, {
    recordEvidence: () => Promise.resolve(true),
    settle: () => { settles++; return Promise.resolve("settled"); },
    release: () => Promise.resolve(),
  });
  assertEquals(settles, 1);
});
