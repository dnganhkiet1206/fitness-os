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
