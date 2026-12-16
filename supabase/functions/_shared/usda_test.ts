import { assert, assertEquals } from "jsr:@std/assert@1";
import {
  bestMatch, normalizeUsdaFood, scaleNutrients, UsdaClient, usdaApiKey,
} from "./usda.ts";

const generic = (description: string, kcal = 165, dataType = "SR Legacy", extra: object = {}) =>
  normalizeUsdaFood({
    fdcId: Math.floor(Math.random() * 1e6), description, dataType, ...extra,
    foodNutrients: [
      { nutrientId: 208, value: kcal }, { nutrientId: 203, value: 31 },
      { nutrientId: 205, value: 0 }, { nutrientId: 204, value: 3.6 },
    ],
  })!;

Deno.test("usda: exact generic match accepted with confidence", () => {
  const m = bestMatch("grilled chicken breast", null, [
    generic("Chicken, broiler or fryers, breast, meat only, cooked, grilled", 165),
    generic("Chicken, broiler or fryers, wing, meat and skin, cooked, roasted", 203),
  ]);
  assert(m && m.kind === "generic" && m.confidence >= 0.8);
});

Deno.test("usda: raw vs cooked mismatch rejected", () => {
  const m = bestMatch("grilled chicken breast", null, [
    generic("Chicken, broiler or fryers, breast, meat only, raw", 120),
  ]);
  assertEquals(m, null);
  const rice = bestMatch("cooked white rice", null, [
    generic("Rice, white, long-grain, regular, raw, unenriched", 365),
  ]);
  assertEquals(rice, null);
});

Deno.test("usda: similar name different food rejected", () => {
  const m = bestMatch("chicken nuggets", null, [
    generic("Chicken, broiler or fryers, breast, meat only, cooked, grilled"),
  ]);
  assertEquals(m, null);
});

Deno.test("usda: branded exact match preferred with brand agreement", () => {
  const bar = generic("Protein Bar, Chocolate", 210, "Branded", { brandOwner: "Quest Nutrition", gtinUpc: "008888493210" });
  const other = generic("Protein Bar, Chocolate", 210, "Branded", { brandOwner: "Other Co" });
  const m = bestMatch("protein bar chocolate", "Quest", [other, bar]);
  assert(m && m.kind === "branded" && m.food.brand === "Quest Nutrition");
});

Deno.test("usda: normalization keeps missing null and converts kJ", () => {
  const f = normalizeUsdaFood({
    fdcId: 1, description: "Test food", dataType: "Foundation",
    foodNutrients: [{ nutrientId: 268, value: 836.8 }, { nutrientId: 203, value: 10 }],
  })!;
  assertEquals(f.per100g.kcal, 200);
  assertEquals(f.per100g.fat_g, null);
  const scaled = scaleNutrients(f.per100g, 50);
  assertEquals(scaled.kcal, 100);
  assertEquals(scaled.fat_g, null);
});

Deno.test("usda: per-100g scaling, not per-serving confusion", () => {
  const f = generic("Oats", 389);
  assertEquals(scaleNutrients(f.per100g, 40).kcal, 155.6);
  assertEquals(scaleNutrients(f.per100g, 100).kcal, 389);
});

Deno.test("usda: invalid payloads normalize to null", () => {
  assertEquals(normalizeUsdaFood(null), null);
  assertEquals(normalizeUsdaFood({ description: "x" }), null);
  assertEquals(normalizeUsdaFood({ fdcId: 1 }), null);
});

Deno.test("usda: missing key disables client", () => {
  assertEquals(usdaApiKey(() => undefined), null);
  assertEquals(usdaApiKey(() => "  "), null);
  assertEquals(usdaApiKey(() => " k "), "k");
});

function fakeFetch(responses: Response[]) {
  let calls = 0;
  return {
    calls: () => calls,
    fn: ((_url: string, _init?: RequestInit) => Promise.resolve(responses[Math.min(calls++, responses.length - 1)])) as typeof fetch,
  };
}

Deno.test("usda: search parses mocked response and caches", async () => {
  const payload = { foods: [{ fdcId: 9, description: "Egg, whole, cooked, hard-boiled", dataType: "SR Legacy",
    foodNutrients: [{ nutrientId: 208, value: 155 }] }] };
  const fake = fakeFetch([new Response(JSON.stringify(payload), { status: 200 })]);
  const store = new Map<string, unknown>();
  const cache = {
    get: (k: string) => Promise.resolve(store.get(k) ?? null),
    set: (k: string, v: unknown) => { store.set(k, v); return Promise.resolve(); },
  };
  const client = new UsdaClient("test-key", { fetchFn: fake.fn, cache, sleep: () => Promise.resolve() });
  const first = await client.search("hard boiled egg");
  const second = await client.search("hard boiled egg");
  assertEquals(first.length, 1);
  assertEquals(second.length, 1);
  assertEquals(fake.calls(), 1); // second served from cache
});

Deno.test("usda: 429 retries once honoring Retry-After, then succeeds", async () => {
  const fake = fakeFetch([
    new Response("slow down", { status: 429, headers: { "retry-after": "1" } }),
    new Response(JSON.stringify({ foods: [] }), { status: 200 }),
  ]);
  const sleeps: number[] = [];
  const client = new UsdaClient("k", { fetchFn: fake.fn, sleep: (ms) => { sleeps.push(ms); return Promise.resolve(); } });
  assertEquals(await client.search("rice"), []);
  assertEquals(fake.calls(), 2);
  assertEquals(sleeps, [1000]);
});

Deno.test("usda: network failure and 4xx fail soft to empty/null", async () => {
  const down = new UsdaClient("k", {
    fetchFn: (() => Promise.reject(new Error("down"))) as typeof fetch,
    sleep: () => Promise.resolve(),
  });
  assertEquals(await down.search("rice"), []);
  assertEquals(await down.detail(123), null);
  const fake = fakeFetch([new Response("bad", { status: 400 })]);
  const client = new UsdaClient("k", { fetchFn: fake.fn, sleep: () => Promise.resolve() });
  assertEquals(await client.search("rice"), []);
  assertEquals(fake.calls(), 1); // no retry on 400
});

Deno.test("usda: barcode lookup requires exact GTIN match", async () => {
  const payload = { foods: [
    { fdcId: 1, description: "Cola", dataType: "Branded", gtinUpc: "00049000000443",
      foodNutrients: [{ nutrientId: 208, value: 42 }] },
    { fdcId: 2, description: "Cola Zero", dataType: "Branded", gtinUpc: "00049000000450",
      foodNutrients: [{ nutrientId: 208, value: 0 }] },
  ] };
  const fake = fakeFetch([new Response(JSON.stringify(payload), { status: 200 })]);
  const client = new UsdaClient("k", { fetchFn: fake.fn, sleep: () => Promise.resolve() });
  const hit = await client.byBarcode("049000000443");
  assert(hit && hit.fdcId === 1);
});
