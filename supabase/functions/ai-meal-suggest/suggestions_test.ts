import { assertEquals } from "jsr:@std/assert@1";
import { cleanSuggestions, normalizeFoodTokens } from "./suggestions.ts";

const good = {
  name: "Cơm gà nướng",
  description: "Gà nướng với cơm gạo lứt",
  kcal: 550,
  protein_g: 42,
  carbs_g: 55,
  fat_g: 16,
  ingredients: ["ức gà", "gạo lứt", "rau cải"],
  prep_time_min: 25,
};
const none = { allergies: [], disliked_foods: [] };

Deno.test("cleanSuggestions passes a valid suggestion through unchanged", () => {
  const r = cleanSuggestions([good], none);
  assertEquals(r.suggestions, [good]);
  assertEquals(r.empty_reason, null);
  assertEquals(r.dropped_invalid, 0);
  assertEquals(r.dropped_restricted, 0);
});

Deno.test("cleanSuggestions rebuilds fields and caps at three meals", () => {
  const many = Array.from({ length: 10 }, (_, i) => ({
    ...good,
    name: `Món ${i}`,
    tier: "max",
    user_id: "x",
  }));
  const r = cleanSuggestions(many, none);
  assertEquals(r.suggestions.length, 3);
  assertEquals("tier" in r.suggestions[0], false);
  assertEquals("user_id" in r.suggestions[0], false);
});

Deno.test("cleanSuggestions drops implausible numbers instead of clamping them", () => {
  const bad = [
    { ...good, kcal: -100 },
    { ...good, kcal: 0 },
    { ...good, kcal: 900_000 },
    { ...good, protein_g: -3 },
    { ...good, fat_g: 9_999 },
    { ...good, carbs_g: "nhiều" },
    { ...good, kcal: Number.NaN },
    { ...good, prep_time_min: -5 },
    { ...good, prep_time_min: 100_000 },
    // Macros claim far more energy than the meal contains.
    { ...good, kcal: 100, protein_g: 50, carbs_g: 50, fat_g: 50 },
    // A large kcal figure the macros cannot account for at all.
    { ...good, kcal: 2_000, protein_g: 5, carbs_g: 5, fat_g: 2 },
  ];
  for (const row of bad) {
    const r = cleanSuggestions([row], none);
    assertEquals(r.suggestions.length, 0, JSON.stringify(row));
    assertEquals(r.empty_reason, "no_valid_suggestions");
  }
});

Deno.test("cleanSuggestions keeps missing missing and drops missing macros", () => {
  // No description / ingredients / prep time: omitted, not invented.
  const { description: _d, ingredients: _i, prep_time_min: _p, ...bare } = good;
  const r = cleanSuggestions([bare], none);
  assertEquals(r.suggestions.length, 1);
  assertEquals("description" in r.suggestions[0], false);
  assertEquals("ingredients" in r.suggestions[0], false);
  assertEquals("prep_time_min" in r.suggestions[0], false);
  // A missing macro is not a measured zero — the suggestion goes.
  const { protein_g: _protein, ...noProtein } = good;
  assertEquals(cleanSuggestions([noProtein], none).suggestions.length, 0);
  assertEquals(cleanSuggestions([{ ...good, protein_g: null }], none).suggestions.length, 0);
  assertEquals(cleanSuggestions([{ ...good, kcal: "" }], none).suggestions.length, 0);
});

Deno.test("cleanSuggestions drops a suggestion matching an allergy, diacritics or not", () => {
  const shrimp = {
    ...good,
    name: "Gỏi cuốn tôm",
    ingredients: ["tôm sú", "bánh tráng", "rau thơm"],
  };
  // Allergy written without diacritics still matches the dish.
  const r = cleanSuggestions([shrimp, good], { allergies: ["tom"], disliked_foods: [] });
  assertEquals(r.suggestions.map((s) => s.name), [good.name]);
  assertEquals(r.dropped_restricted, 1);
  // Multi-word allergy matches as a phrase inside an ingredient.
  const peanut = { ...good, name: "Gà sốt", ingredients: ["ức gà", "đậu phộng rang"] };
  assertEquals(
    cleanSuggestions([peanut], { allergies: ["đậu phộng"], disliked_foods: [] }).suggestions.length,
    0,
  );
  // English plural on either side still matches.
  const pb = { ...good, name: "Peanut noodles", ingredients: ["peanuts", "noodles"] };
  assertEquals(
    cleanSuggestions([pb], { allergies: ["peanut"], disliked_foods: [] }).suggestions.length,
    0,
  );
  // One profile entry listing several foods matches each of them.
  assertEquals(
    cleanSuggestions([shrimp], { allergies: ["cua, tôm"], disliked_foods: [] }).suggestions.length,
    0,
  );
});

Deno.test("cleanSuggestions drops disliked foods and reports an all-filtered empty", () => {
  const r = cleanSuggestions([good], { allergies: [], disliked_foods: ["ức gà"] });
  assertEquals(r.suggestions, []);
  assertEquals(r.empty_reason, "all_filtered_by_restrictions");
  assertEquals(r.dropped_restricted, 1);
});

Deno.test("cleanSuggestions does not match a restriction inside a longer word", () => {
  // "gà" (chicken) is not inside "gạo" (rice) once tokenised.
  const rice = { ...good, name: "Cơm gạo lứt", ingredients: ["gạo lứt", "rau cải"] };
  const r = cleanSuggestions([rice], { allergies: ["gà"], disliked_foods: [] });
  assertEquals(r.suggestions.length, 1);
});

Deno.test("cleanSuggestions treats unreadable ingredients safely", () => {
  // A non-string ingredient cannot be checked, so the dish is dropped —
  // stripping it could strip the allergen itself.
  const unknown = { ...good, ingredients: ["ức gà", { name: "tôm" }] };
  assertEquals(cleanSuggestions([unknown], none).suggestions.length, 0);
  assertEquals(
    cleanSuggestions([{ ...good, ingredients: "ức gà" }], none).suggestions.length,
    0,
  );
  // With restrictions on file, a dish naming no ingredients cannot be
  // verified and is dropped; without restrictions it passes as-is.
  const { ingredients: _i, ...noIngredients } = good;
  const restricted = cleanSuggestions([noIngredients], {
    allergies: ["tôm"],
    disliked_foods: [],
  });
  assertEquals(restricted.suggestions.length, 0);
  assertEquals(restricted.empty_reason, "all_filtered_by_restrictions");
  assertEquals(cleanSuggestions([noIngredients], none).suggestions.length, 1);
  assertEquals(
    cleanSuggestions([{ ...good, ingredients: [] }], { allergies: ["tôm"], disliked_foods: [] })
      .suggestions.length,
    0,
  );
});

Deno.test("cleanSuggestions handles a model that returned nothing usable", () => {
  assertEquals(cleanSuggestions([], none).empty_reason, "model_returned_none");
  assertEquals(cleanSuggestions(undefined, none).empty_reason, "model_returned_none");
  assertEquals(cleanSuggestions("nope", none).suggestions, []);
  assertEquals(cleanSuggestions([null, 42, "x"], none).empty_reason, "no_valid_suggestions");
  // Duplicate dishes collapse to one.
  assertEquals(cleanSuggestions([good, { ...good }], none).suggestions.length, 1);
});

Deno.test("normalizeFoodTokens strips diacritics and folds plurals", () => {
  assertEquals(normalizeFoodTokens("Đậu phộng rang!"), ["dau", "phong", "rang"]);
  assertEquals(normalizeFoodTokens("Peanuts & berries"), ["peanut", "berry"]);
});
