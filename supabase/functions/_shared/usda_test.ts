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
  const scaled = scaleNutrients(f.per100, 50)!;
  assertEquals(scaled.kcal, 100);
  assertEquals(scaled.fat_g, null);
});

Deno.test("usda: per-100g scaling, not per-serving confusion", () => {
  const f = generic("Oats", 389);
  assertEquals(scaleNutrients(f.per100, 40)?.kcal, 155.6);
  assertEquals(scaleNutrients(f.per100, 100)?.kcal, 389);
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

import { enrichedValid } from "./usda.ts";

Deno.test("usda R3: api_key query auth, no X-Api-Key header", async () => {
  let seenUrl = ""; let seenHeaders: Headers | undefined;
  const client = new UsdaClient("secret-key-123", {
    fetchFn: ((url: string, init?: RequestInit) => {
      seenUrl = url; seenHeaders = new Headers(init?.headers);
      return Promise.resolve(new Response(JSON.stringify({ foods: [] }), { status: 200 }));
    }) as typeof fetch,
    sleep: () => Promise.resolve(),
  });
  await client.search("rice");
  assert(seenUrl.includes("api_key=secret-key-123"));
  assertEquals(seenHeaders?.get("x-api-key"), null);
});

Deno.test("usda R3: gram/ml basis fixtures refuse cross-unit scaling", () => {
  const fixtures: [string, string, number][] = [
    ["Water", "ml", 0], ["Milk, whole", "ml", 61], ["Oil, olive", "ml", 884],
    ["Orange juice", "ml", 45], ["Syrup, maple", "ml", 260],
  ];
  for (const [name, unit, kcal] of fixtures) {
    const f = normalizeUsdaFood({ fdcId: 7, description: name, dataType: "Branded",
      servingSize: 240, servingSizeUnit: unit,
      foodNutrients: [{ nutrientId: 208, value: kcal }, { nutrientId: 203, value: 1 },
        { nutrientId: 205, value: 5 }, { nutrientId: 204, value: 1 }] })!;
    assertEquals(f.basis, "per_100ml");
    assertEquals(scaleNutrients(f.per100, 240, f.basis, "g"), null); // no density guess
    assert(scaleNutrients(f.per100, 240, f.basis, "ml") !== null);
  }
  const solid = generic("Rice, cooked", 130);
  assertEquals(solid.basis, "per_100g");
  assertEquals(scaleNutrients(solid.per100, 200, solid.basis, "ml"), null);
  assertEquals(scaleNutrients(solid.per100, 200, solid.basis, "g")?.kcal, 260);
});

Deno.test("usda R3: negative search cached, concurrent identical deduped", async () => {
  let calls = 0;
  const store = new Map<string, unknown>();
  const cache = { get: (k: string) => Promise.resolve(store.get(k) ?? null),
    set: (k: string, v: unknown) => { store.set(k, v); return Promise.resolve(); } };
  const client = new UsdaClient("k", { cache, sleep: () => Promise.resolve(),
    fetchFn: (() => { calls++; return Promise.resolve(
      new Response(JSON.stringify({ foods: [] }), { status: 200 })); }) as typeof fetch });
  const [a, b] = await Promise.all([client.search("nonexistent dish xyz"), client.search("nonexistent dish xyz")]);
  assertEquals(a, []); assertEquals(b, []);
  assertEquals(calls, 1);
  await client.search("nonexistent dish xyz"); // negative cache hit
  assertEquals(calls, 1);
});

Deno.test("usda R3: enriched validation rejects implausible, keeps missing null", () => {
  const ok = { kcal: 250, protein_g: 30, carbs_g: 10, fat_g: 10, fiber_g: null, sugar_g: null, sodium_mg: null };
  assert(enrichedValid(ok, 200));
  assert(!enrichedValid({ ...ok, kcal: 5000 }, 200)); // density impossible
  assert(!enrichedValid({ ...ok, protein_g: 500 }, 200)); // macros outweigh serving
  assert(!enrichedValid({ ...ok, kcal: null }, 200));
  assert(!enrichedValid({ ...ok, fat_g: null }, 200));
});

Deno.test("usda R3: cache fail-soft on read/write errors", async () => {
  const { supabaseUsdaCache } = await import("./usda.ts");
  const broken = { from: () => { throw new Error("down"); } };
  const cache = supabaseUsdaCache(broken as never);
  // get/set surface errors to UsdaClient, which catches them (fail-soft).
  const client = new UsdaClient("k", { cache, sleep: () => Promise.resolve(),
    fetchFn: (() => Promise.resolve(new Response(JSON.stringify({ foods: [
      { fdcId: 3, description: "Egg", dataType: "SR Legacy",
        foodNutrients: [{ nutrientId: 208, value: 155 }] }] }), { status: 200 }))) as typeof fetch });
  const foods = await client.search("egg");
  assertEquals(foods.length, 1);
});

/* ── NUT-03: canonical_en/brand matching, preparation groups, ambiguity ── */

Deno.test("usda NUT-03: canonical prep matches same-group FDC wording, never raw/fried", () => {
  // "Ức gà nướng" → canonical "grilled chicken breast"; FDC lists the same
  // dry-heat food as "cooked, roasted". Exact-word gating refused it.
  const roasted = bestMatch("grilled chicken breast", null, [
    generic("Chicken, broiler or fryers, breast, meat only, cooked, roasted", 165, "SR Legacy", { fdcId: 101 }),
  ]);
  assert(roasted && roasted.confidence >= 0.8);
  // Cross-group still refuses: fried (added fat) and raw are different foods.
  assertEquals(bestMatch("grilled chicken breast", null, [
    generic("Chicken, broiler or fryers, breast, meat only, cooked, fried", 220, "SR Legacy", { fdcId: 102 }),
  ]), null);
  assertEquals(bestMatch("steamed broccoli", null, [
    generic("Broccoli, raw", 34, "SR Legacy", { fdcId: 103 }),
  ]), null);
  // Wet-heat synonyms satisfy each other.
  const poached = bestMatch("poached egg", null, [
    generic("Egg, whole, cooked, hard-boiled", 155, "SR Legacy", { fdcId: 104 }),
  ]);
  assert(poached !== null);
});

Deno.test("usda NUT-03: attribute contradiction refused, FDC silence accepted", () => {
  assertEquals(bestMatch("grilled skinless chicken breast", null, [
    generic("Chicken, broiler or fryers, breast, meat and skin, cooked, grilled", 190, "SR Legacy", { fdcId: 111 }),
  ]), null);
  const meatOnly = bestMatch("grilled skinless chicken breast", null, [
    generic("Chicken, broiler or fryers, breast, meat only, cooked, grilled", 165, "SR Legacy", { fdcId: 112 }),
  ]);
  assert(meatOnly !== null);
  assertEquals(bestMatch("unsweetened almond milk", null, [
    generic("Almond milk, sweetened, vanilla", 30, "Branded", { fdcId: 113 }),
  ]), null);
});

Deno.test("usda NUT-03: stated brand rejects wrong-brand and unverifiable branded records", () => {
  const wrong = generic("Protein Bar, Chocolate", 210, "Branded", { fdcId: 121, brandOwner: "Other Co" });
  assertEquals(bestMatch("protein bar chocolate", "Quest", [wrong]), null);
  const unstated = generic("Protein Bar, Chocolate", 210, "Branded", { fdcId: 122 });
  assertEquals(bestMatch("protein bar chocolate", "Quest", [unstated]), null);
  const right = generic("Protein Bar, Chocolate", 210, "Branded", { fdcId: 123, brandOwner: "Quest Nutrition" });
  const m = bestMatch("protein bar chocolate", "Quest", [wrong, right]);
  assert(m && m.food.fdcId === 123 && m.kind === "branded");
});

Deno.test("usda NUT-03: duplicate records are not ambiguity; rival foods are", () => {
  const desc = "Chicken, broiler or fryers, breast, meat only, cooked, grilled";
  const dup = bestMatch("grilled chicken breast", null, [
    generic(desc, 165, "Foundation", { fdcId: 131 }),
    generic(desc, 167, "SR Legacy", { fdcId: 132 }),
  ]);
  assert(dup !== null);
  // No preparation stated and two preparations score alike: refuse rather
  // than silently pick one.
  assertEquals(bestMatch("chicken breast", null, [
    generic("Chicken, broiler or fryers, breast, meat only, cooked, grilled", 165, "SR Legacy", { fdcId: 133 }),
    generic("Chicken, broiler or fryers, breast, meat only, cooked, roasted", 165, "SR Legacy", { fdcId: 134 }),
  ]), null);
});

Deno.test("usda NUT-03: unstated prep does not resolve meat to raw; raw fruit still matches", () => {
  assertEquals(bestMatch("chicken breast", null, [
    generic("Chicken, broiler or fryers, breast, meat only, raw", 120, "SR Legacy", { fdcId: 141 }),
  ]), null);
  const cooked = bestMatch("chicken breast", null, [
    generic("Chicken, broiler or fryers, breast, meat only, raw", 120, "SR Legacy", { fdcId: 142 }),
    generic("Chicken, broiler or fryers, breast, meat only, cooked, roasted", 165, "SR Legacy", { fdcId: 143 }),
  ]);
  assert(cooked && cooked.food.fdcId === 143);
  const apple = bestMatch("apples", null, [
    generic("Apples, raw, with skin", 52, "SR Legacy", { fdcId: 144 }),
  ]);
  assert(apple !== null);
});
