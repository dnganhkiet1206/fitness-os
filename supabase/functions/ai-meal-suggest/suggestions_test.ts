import { assertEquals } from "jsr:@std/assert@1";
import {
  cleanSuggestions,
  normalizeFoodTokens,
  profileRestrictionsUnavailable,
} from "./suggestions.ts";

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
  const rice = {
    ...good,
    name: "Cơm gạo lứt",
    description: "Cơm gạo lứt với rau cải",
    ingredients: ["gạo lứt", "rau cải"],
  };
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
  assertEquals(normalizeFoodTokens("tomatoes peaches"), ["tomato", "peach"]);
});

const dish = (name: string, ingredients: string[], description = "Món gợi ý") => ({
  ...good,
  name,
  description,
  ingredients,
});
const kept = (row: unknown, allergies: string[]) =>
  cleanSuggestions([row], { allergies, disliked_foods: [] }).suggestions.length;

Deno.test("canonical stored allergies match Vietnamese dishes via synonyms", () => {
  // The exact values Profile.swift stores, against dishes as the model
  // writes them in Vietnamese — a literal match would miss every one.
  assertEquals(kept(dish("Cá hồi áp chảo", ["cá hồi", "bông cải"]), ["Fish"]), 0);
  assertEquals(kept(dish("Gà kho", ["ức gà", "nước mắm"]), ["Fish"]), 0);
  assertEquals(kept(dish("Tôm hấp", ["tôm sú"]), ["Shellfish"]), 0);
  assertEquals(kept(dish("Cua rang me", ["cua", "me"]), ["Shellfish"]), 0);
  assertEquals(kept(dish("Gà sốt đậu phộng", ["ức gà", "đậu phộng"]), ["Peanuts"]), 0);
  assertEquals(kept(dish("Trứng chiên", ["trứng gà"]), ["Eggs"]), 0);
  assertEquals(kept(dish("Đậu hũ sốt cà", ["đậu hũ", "cà chua"]), ["Soy"]), 0);
  assertEquals(kept(dish("Bánh mì thịt", ["bánh mì", "thịt nguội"]), ["Wheat"]), 0);
  assertEquals(kept(dish("Sữa chua trái cây", ["sữa chua", "dâu"]), ["Dairy"]), 0);
  assertEquals(kept(dish("Salad hạnh nhân", ["rau xà lách", "hạnh nhân"]), ["Tree nuts"]), 0);
  // And in English/Spanish, as the model writes for those users.
  assertEquals(kept(dish("Grilled salmon", ["salmon", "rice"]), ["Fish"]), 0);
  assertEquals(kept(dish("Camarones al ajillo", ["camarones", "ajo"]), ["Shellfish"]), 0);
  assertEquals(kept(dish("Tortilla", ["huevos", "papa"]), ["Eggs"]), 0);
  assertEquals(kept(dish("Queso fundido", ["queso"]), ["Dairy"]), 0);
});

Deno.test("legacy vi/es stored labels expand to the same synonym sets", () => {
  assertEquals(kept(dish("Tôm hấp", ["tôm sú"]), ["Hải sản"]), 0);
  assertEquals(kept(dish("Cá hồi áp chảo", ["cá hồi"]), ["Cá"]), 0);
  assertEquals(kept(dish("Sữa chua", ["sữa chua"]), ["Sữa"]), 0);
  assertEquals(kept(dish("Gà sốt lạc", ["ức gà", "lạc rang"]), ["Đậu phộng"]), 0);
  assertEquals(kept(dish("Salad óc chó", ["óc chó", "rau"]), ["Hạt cây"]), 0);
  assertEquals(kept(dish("Trứng luộc", ["trứng"]), ["Trứng"]), 0);
  assertEquals(kept(dish("Đậu phụ chiên", ["đậu phụ"]), ["Đậu nành"]), 0);
  assertEquals(kept(dish("Mì ống sốt bò", ["mì ống", "thịt bò"]), ["Lúa mì"]), 0);
  assertEquals(kept(dish("Grilled shrimp", ["shrimp"]), ["Mariscos"]), 0);
  assertEquals(kept(dish("Cheese omelette", ["cheese", "egg"]), ["Lácteos"]), 0);
  assertEquals(kept(dish("Peanut sauce chicken", ["peanut butter"]), ["Cacahuetes"]), 0);
  assertEquals(kept(dish("Walnut salad", ["walnuts"]), ["Frutos secos"]), 0);
  assertEquals(kept(dish("Egg fried rice", ["egg", "rice"]), ["Huevos"]), 0);
  assertEquals(kept(dish("Tofu stir fry", ["tofu"]), ["Soja"]), 0);
  assertEquals(kept(dish("Pasta pomodoro", ["pasta", "tomato"]), ["Trigo"]), 0);
  assertEquals(kept(dish("Salmon a la plancha", ["salmón"]), ["Pescado"]), 0);
});

Deno.test("synonym expansion does not drop unrelated dishes", () => {
  assertEquals(kept(dish("Sô cô la đen", ["sô cô la", "hạt chia"]), ["Shellfish"]), 1);
  assertEquals(kept(dish("Chia pudding", ["hạt chia", "nước cốt dừa"]), ["Tree nuts"]), 1);
  assertEquals(kept(dish("Mì gạo xào rau", ["mì gạo", "rau cải"]), ["Wheat"]), 1);
  assertEquals(kept(good, ["Fish", "Shellfish", "Dairy", "Eggs"]), 1);
  // Accepted false positives, documented in suggestions.ts: coconut milk
  // matches Dairy through "sữa"; tomato matches Fish through cá/cà.
  assertEquals(kept(dish("Chè dừa", ["sữa dừa", "đậu xanh"]), ["Dairy"]), 0);
  assertEquals(kept(dish("Salad cà chua", ["cà chua", "dưa leo"]), ["Fish"]), 0);
});

Deno.test("cleanSuggestions scans the description the client displays", () => {
  const row = dish("Gà nướng", ["ức gà", "rau cải"], "Phủ sốt tôm cay");
  assertEquals(kept(row, ["Shellfish"]), 0);
  assertEquals(kept(row, ["Fish"]), 1);
});

Deno.test("a parenthetical note is not a restriction of its own", () => {
  // "đậu phộng (rang)" must not restrict everything roasted.
  const roasted = dish("Gà rang muối", ["ức gà", "muối"]);
  assertEquals(
    cleanSuggestions([roasted], { allergies: ["đậu phộng (rang)"], disliked_foods: [] })
      .suggestions.length,
    1,
  );
  const peanut = dish("Gà sốt", ["ức gà", "đậu phộng rang"]);
  assertEquals(
    cleanSuggestions([peanut], { allergies: ["đậu phộng (rang)"], disliked_foods: [] })
      .suggestions.length,
    0,
  );
});

Deno.test("staple en/es synonyms and tier-2 foods match their categories", () => {
  assertEquals(kept(dish("Garlic bread", ["bread", "garlic"]), ["Wheat"]), 0);
  assertEquals(kept(dish("Pancakes", ["flour", "milk"]), ["Wheat"]), 0);
  assertEquals(kept(dish("Tortillas de harina", ["harina", "agua"]), ["Wheat"]), 0);
  assertEquals(kept(dish("Salsa de cacahuate", ["cacahuate"]), ["Peanuts"]), 0);
  assertEquals(kept(dish("Ngao hấp sả", ["ngao", "sả"]), ["Shellfish"]), 0);
  assertEquals(kept(dish("Tilapia al horno", ["tilapia"]), ["Fish"]), 0);
  assertEquals(kept(dish("Catfish sandwich", ["catfish"]), ["Fish"]), 0);
  // Custard is milk and egg; either allergy drops it.
  assertEquals(kept(dish("Custard tart", ["custard"]), ["Dairy"]), 0);
  assertEquals(kept(dish("Custard tart", ["custard"]), ["Eggs"]), 0);
  assertEquals(kept(dish("Rau muống xào tương đậu", ["rau muống", "tương đậu"]), ["Soy"]), 0);
  assertEquals(kept(dish("Bánh bao thịt", ["bánh bao", "thịt heo"]), ["Wheat"]), 0);
  assertEquals(kept(dish("Pan integral con aguacate", ["pan integral"]), ["Wheat"]), 0);
});

Deno.test("bare pan and tương do not drop unrelated dishes", () => {
  // "pan" is English cookware; "tương ớt" is chilli sauce, not soy.
  const seared = dish("Pan-seared chicken", ["chicken breast"], "Sheet pan dinner");
  assertEquals(kept(seared, ["Wheat"]), 1);
  assertEquals(kept(dish("Gà chiên tương ớt", ["ức gà", "tương ớt"]), ["Soy"]), 1);
});

Deno.test("an unclosed parenthetical note is still a note", () => {
  const peanut = dish("Gà sốt", ["ức gà", "đậu phộng"]);
  assertEquals(
    cleanSuggestions([peanut], { allergies: ["đậu phộng (rang"], disliked_foods: [] })
      .suggestions.length,
    0,
  );
  const roasted = dish("Gà rang muối", ["ức gà", "muối"]);
  assertEquals(
    cleanSuggestions([roasted], { allergies: ["đậu phộng (rang"], disliked_foods: [] })
      .suggestions.length,
    1,
  );
});

Deno.test("profileRestrictionsUnavailable fails closed only on real read errors", () => {
  assertEquals(profileRestrictionsUnavailable(null), false);
  assertEquals(profileRestrictionsUnavailable(undefined), false);
  // No profile row yet: no restrictions on file, proceed as before.
  assertEquals(profileRestrictionsUnavailable({ code: "PGRST116" }), false);
  assertEquals(profileRestrictionsUnavailable({ code: "42501" }), true);
  assertEquals(profileRestrictionsUnavailable(new Error("down")), true);
});
