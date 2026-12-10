import { assertEquals } from "https://deno.land/std@0.168.0/testing/asserts.ts";
import {
  capByteStream,
  capPromptValue,
  capTextArray,
  fitWholeItems,
  isHttpsProviderUrl,
  providerTimeoutMs,
  readResponseJsonCapped,
  readResponseTextCapped,
  readStreamCapped,
  truncateUtf8,
  utf8Bytes,
} from "./caps.ts";

const streamOf = (parts: string[], onPull?: () => void) => {
  const enc = new TextEncoder();
  let i = 0;
  return new ReadableStream<Uint8Array>({
    pull(c) {
      onPull?.();
      if (i < parts.length) c.enqueue(enc.encode(parts[i++]));
      else c.close();
    },
  });
};

Deno.test("readStreamCapped stops pulling after the ceiling", async () => {
  let pulls = 0;
  const out = await readStreamCapped(
    streamOf(Array(100).fill("x".repeat(600)), () => pulls++),
    1024,
  );
  assertEquals(out, { ok: false, reason: "too_large" });
  if (pulls > 5) throw new Error(`kept reading: ${pulls} pulls`);
});

Deno.test("readStreamCapped accepts exactly the ceiling and times out a hung stream", async () => {
  const exact = await readStreamCapped(streamOf(["abcd"]), 4);
  assertEquals(exact.ok && exact.bytes.length, 4);
  const hung = new ReadableStream<Uint8Array>({ pull() {/* never */} });
  assertEquals(await readStreamCapped(hung, 1024, 20), {
    ok: false,
    reason: "timeout",
  });
});

Deno.test("prompt values cap DB strings, arrays, keys, and depth", () => {
  const out = capPromptValue({
    name: "x".repeat(500),
    allergies: Array.from(
      { length: 100 },
      (_, i) => `food-${i}-${"y".repeat(100)}`,
    ),
    nested: { a: { b: { c: { d: { e: { f: { g: "deep" } } } } } } },
    bad: Number.NaN,
  }, { maxStringChars: 40, maxArrayItems: 5 }) as Record<string, unknown>;
  assertEquals((out.name as string).length, 40);
  assertEquals((out.allergies as string[]).length, 5);
  assertEquals((out.allergies as string[])[0].length, 40);
  assertEquals(out.bad, null);
  assertEquals(capTextArray(["a".repeat(10), 3, "b"], 1, 4), ["aaaa"]);
  assertEquals(capTextArray("nope", 1, 4), null);
});

Deno.test("fitWholeItems and truncateUtf8 respect byte budgets", () => {
  assertEquals(fitWholeItems(["aaaa", "bbbb", "cc"], 9), ["aaaa", "bbbb"]);
  assertEquals(utf8Bytes(truncateUtf8("ếếế", 4)), 3);
});

Deno.test("provider URL must be HTTPS without credentials; timeout is capped", () => {
  assertEquals(
    isHttpsProviderUrl("https://ai.example/v1/chat/completions"),
    true,
  );
  for (
    const bad of [
      "http://ai.example/v1",
      "https://user:pass@ai.example/v1",
      "file:///etc/passwd",
      "not a url",
      `https://ai.example/${"x".repeat(3000)}`,
    ]
  ) assertEquals(isHttpsProviderUrl(bad), false, bad.slice(0, 40));
  assertEquals(providerTimeoutMs(undefined), 20_000);
  assertEquals(providerTimeoutMs("80"), 80);
  assertEquals(providerTimeoutMs("999999999"), 60_000);
  assertEquals(providerTimeoutMs("20s"), 20_000);
  assertEquals(providerTimeoutMs("1000", true), 45_000);
  assertEquals(providerTimeoutMs("999999999", true), 60_000);
});

Deno.test("provider response JSON and error text are byte-capped", async () => {
  const ok = await readResponseJsonCapped(
    new Response('{"usage":{"total_tokens":3}}'),
    1024,
  );
  assertEquals(ok, { usage: { total_tokens: 3 } });
  let threw = false;
  try {
    await readResponseJsonCapped(
      new Response(JSON.stringify({ x: "y".repeat(5000) })),
      1024,
    );
  } catch {
    threw = true;
  }
  assertEquals(threw, true);
  const text = await readResponseTextCapped(
    new Response("e".repeat(50_000)),
    1024,
  );
  assertEquals(text.length, 1024);
});

Deno.test("capByteStream terminates an unbounded stream at the ceiling", async () => {
  const capped = capByteStream(streamOf(Array(20).fill("x".repeat(100))), 250);
  const read = await readStreamCapped(capped, 10_000);
  assertEquals(read.ok && read.bytes.length, 250);
});
