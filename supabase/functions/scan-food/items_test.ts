import { assertEquals } from "jsr:@std/assert@1";
import { clampItems, nutritionConsistent } from "./items.ts";

const good = {
  food_name: "Phở bò", serving_g: 500, kcal: 450, protein_g: 28, carbs_g: 55, fat_g: 12, fiber_g: 3,
  portion_desc: "1 tô vừa, ~500 g", confidence: "medium",
};
const one = (it: unknown) => clampItems({ items: [it] }).items as Record<string, unknown>[];

Deno.test("clampItems keeps a consistent item and rebuilds its fields", () => {
  const items = one({ ...good, tier: "max", user_id: "x" });
  assertEquals(items.length, 1);
  assertEquals(items[0].food_name, "Phở bò");
  assertEquals(items[0].confidence, "medium");
  assertEquals("tier" in items[0], false);
});

Deno.test("clampItems drops missing/negative/huge numbers instead of zeroing them", () => {
  assertEquals(one({ ...good, protein_g: null }).length, 0);
  assertEquals(one({ food_name: "x", kcal: 100 }).length, 0);
  assertEquals(one({ ...good, fat_g: -3 }).length, 0);
  assertEquals(one({ ...good, kcal: 900_000 }).length, 0);
  assertEquals(one({ ...good, kcal: "1e12" }).length, 0);
  assertEquals(clampItems(null).items.length, 0);
  assertEquals(clampItems({ items: "nope" }).items.length, 0);
});

Deno.test("nutritionConsistent rejects the impossible, tolerates fibre and alcohol", () => {
  // Macros claim far more energy than the food contains.
  assertEquals(nutritionConsistent(100, 50, 50, 50, 0, 500), false);
  // Invented kcal the macros cannot account for.
  assertEquals(nutritionConsistent(2_000, 5, 10, 2, 0, 500), false);
  // Beer: alcohol energy is in no macro here.
  assertEquals(nutritionConsistent(150, 1, 13, 0, 0, 330), true);
  // High-fibre food: fibre discounted inside the carb figure.
  assertEquals(nutritionConsistent(200, 8, 40, 2, 15, 250), true);
  // Macros outweigh the serving; energy density above pure fat.
  assertEquals(nutritionConsistent(450, 28, 55, 12, 3, 50), false);
  assertEquals(nutritionConsistent(900, 0, 0, 100, 0, 50), false);
  // Water: a real zero.
  assertEquals(nutritionConsistent(0, 0, 0, 0, 0, 330), true);
});

Deno.test("clampItems forces low confidence when the serving weight is unknown", () => {
  const items = one({ ...good, serving_g: null, confidence: "high" });
  assertEquals(items.length, 1);
  assertEquals(items[0].serving_g, 0);
  assertEquals(items[0].confidence, "low");
});

Deno.test("clampItems caps the item count", () => {
  const items = clampItems({ items: Array.from({ length: 500 }, () => ({ ...good })) }).items;
  assertEquals(items.length, 20);
});

Deno.test("nutritionConsistent realistic foods are not falsely rejected (R2)", () => {
  // Beer 355ml: ~150 kcal, 13g carbs, ~14g alcohol — alcohol carries the rest.
  assertEquals(nutritionConsistent(150, 1, 13, 0, 0, 355, 14), true);
  // Wine 150ml: ~125 kcal, 4g carbs, ~14g alcohol.
  assertEquals(nutritionConsistent(125, 0, 4, 0, 0, 150, 14), true);
  // Spirits 45ml: ~100 kcal, no macros, ~14g alcohol.
  assertEquals(nutritionConsistent(100, 0, 0, 0, 0, 45, 14), true);
  // High-fiber: lentils 200g cooked.
  assertEquals(nutritionConsistent(230, 18, 40, 1, 16, 200), true);
  // High-fat: avocado 150g; olive oil 14g; nuts 30g.
  assertEquals(nutritionConsistent(240, 3, 13, 22, 10, 150), true);
  assertEquals(nutritionConsistent(120, 0, 0, 14, 0, 14), true);
  assertEquals(nutritionConsistent(180, 6, 6, 16, 3, 30), true);
  // Mixed meal: burger + fries as one item.
  assertEquals(nutritionConsistent(900, 35, 80, 45, 6, 450), true);
  // Low-macro energy: cola 330ml sugar only; honey 21g.
  assertEquals(nutritionConsistent(140, 0, 35, 0, 0, 330), true);
  assertEquals(nutritionConsistent(64, 0, 17, 0, 0, 21), true);
  // Still rejected: invented kcal macros cannot explain, even with alcohol.
  assertEquals(nutritionConsistent(900, 0, 10, 0, 0, 355, 14), false);
  // Alcohol grams outweighing the serving is impossible.
  assertEquals(nutritionConsistent(700, 0, 0, 0, 0, 45, 100), false);
});

Deno.test("clampItems carries alcohol_g and drops malformed alcohol", () => {
  const beer = one({ food_name: "Beer", serving_g: 355, kcal: 150, protein_g: 1, carbs_g: 13, fat_g: 0, fiber_g: 0, alcohol_g: 14 });
  assertEquals(beer.length, 1);
  assertEquals(beer[0].alcohol_g, 14);
  assertEquals(one({ ...good, alcohol_g: "lots" }).length, 0);
  assertEquals(one({ ...good, alcohol_g: -3 }).length, 0);
});

/* ── NUT-03: canonical_en/brand survive clampItems as search keys ── */

Deno.test("clampItems keeps canonical_en and brand, cleaned (NUT-03)", () => {
  const items = one({
    ...good, food_name: "Ức gà nướng",
    canonical_en: "  grilled   chicken breast ", brand: "  Vinamilk ",
  });
  assertEquals(items.length, 1);
  assertEquals(items[0].canonical_en, "grilled chicken breast");
  assertEquals(items[0].brand, "Vinamilk");
  assertEquals(items[0].food_name, "Ức gà nướng"); // display name untouched
});

Deno.test("clampItems drops unusable canonical_en/brand, keeps the item (NUT-03)", () => {
  // Model returned the Vietnamese name again, prose, or non-strings: no
  // search key, but the item and its AI estimate stay.
  for (const bad of ["Ức gà nướng", "", 42, null, ["grilled chicken"], "!!!"]) {
    const items = one({ ...good, canonical_en: bad, brand: bad });
    assertEquals(items.length, 1);
    assertEquals("canonical_en" in items[0], false);
  }
  const long = one({ ...good, canonical_en: "grilled chicken ".repeat(30), brand: "B".repeat(200) });
  assertEquals((long[0].canonical_en as string).length <= 120, true);
  assertEquals((long[0].brand as string).length <= 80, true);
});
