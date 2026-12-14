import { assertEquals } from "https://deno.land/std@0.168.0/testing/asserts.ts";
import { cleanEstimate, cleanParse, readContext } from "./parse.ts";

Deno.test("keeps valid items, drops bad numbers and kinds", () => {
  const r = cleanParse("```json\n" + JSON.stringify({
    items: [
      { type: "sleep", bed: "02:00", wake: "08:00", minutes: 360 },
      { type: "weight", kg: 1000 },
      { type: "workout", kind: "dance", minutes: 30 },
      { type: "water", ml: null },
      { type: "meal", slot: "dinner", foods: [{ name: "Lẩu", servings: 1 }, { name: "" }] },
    ],
    otherDay: ["hôm qua ngủ muộn"],
  }) + "\n```");
  assertEquals(r.items, [
    { type: "sleep", bed: "02:00", wake: "08:00", minutes: 360 },
    { type: "water", ml: null },
    { type: "meal", slot: "dinner", foods: [{ name: "lẩu", servings: 1, unit: null, grams: null }] },
  ]);
  assertEquals(r.otherDay, ["hôm qua ngủ muộn"]);
});

Deno.test("garbage → empty", () => {
  assertEquals(cleanParse("sorry I can't").items, []);
});

Deno.test("shortcuts pass once; context is trimmed to shape", () => {
  const r = cleanParse(JSON.stringify({ items: [{ type: "meals_like_yesterday" }, { type: "meals_like_yesterday" }, { type: "workout_as_planned" }] }));
  assertEquals(r.items, [{ type: "meals_like_yesterday" }, { type: "workout_as_planned" }]);
  assertEquals(readContext({ recentFoods: ["Phở bò", 3, ""], usualSleep: { bed: "23:00", wake: "7:00" }, weightUnit: "st", evil: "x" }),
    { recentFoods: ["Phở bò"], usualSleep: { bed: "23:00", wake: "7:00" } });
  assertEquals(readContext("nope"), null);
});

Deno.test("estimate: a clean answer passes, rounded", () => {
  const r = cleanEstimate("```json\n" + JSON.stringify({
    status: "ok", name: "Phở bò tái", portion: "1 tô vừa (~500 g)", kcal: 452.4, protein_g: 28.6, carbs_g: 55.2, fat_g: 12.4,
  }) + "\n```");
  assertEquals(r, { mode: "estimate", status: "ok", name: "Phở bò tái", portion: "1 tô vừa (~500 g)", kcal: 452, protein_g: 29, carbs_g: 55, fat_g: 12 });
});

Deno.test("estimate: model says unclear, or garbage → unclear", () => {
  assertEquals(cleanEstimate(JSON.stringify({ status: "unclear" })), { mode: "estimate", status: "unclear" });
  assertEquals(cleanEstimate("sorry"), { mode: "estimate", status: "unclear" });
  assertEquals(cleanEstimate("[]"), { mode: "estimate", status: "unclear" });
});

Deno.test("estimate: missing or out-of-range number → unclear, never half-filled", () => {
  const ok = { status: "ok", name: "x", kcal: 300, protein_g: 20, carbs_g: 30, fat_g: 10 };
  assertEquals(cleanEstimate(JSON.stringify({ ...ok, fat_g: null })).status, "unclear");
  assertEquals(cleanEstimate(JSON.stringify({ ...ok, kcal: 0 })).status, "unclear");
  assertEquals(cleanEstimate(JSON.stringify({ ...ok, kcal: 99999 })).status, "unclear");
  assertEquals(cleanEstimate(JSON.stringify({ ...ok, name: "  " })).status, "unclear");
  assertEquals(cleanEstimate(JSON.stringify({ ...ok, protein_g: "20" })).status, "unclear");
  assertEquals(cleanEstimate(JSON.stringify(ok)).status, "ok");
});

Deno.test("estimate: macros that cannot add up to the kcal → unclear", () => {
  // 100 g protein + 100 g carbs = 800 kcal from macros, stated 200.
  assertEquals(cleanEstimate(JSON.stringify({ status: "ok", name: "x", kcal: 200, protein_g: 100, carbs_g: 100, fat_g: 0 })).status, "unclear");
  // 5 g of everything = 85 kcal, stated 900.
  assertEquals(cleanEstimate(JSON.stringify({ status: "ok", name: "x", kcal: 900, protein_g: 5, carbs_g: 5, fat_g: 5 })).status, "unclear");
});
