/**
 * ai-meal-suggest: the model's suggestions, reduced to ones safe to show.
 *
 * Split out of `index.ts` (AI-02, Phase 0, 16/12/2026) so Deno tests can
 * drive it directly — importing `index.ts` starts `serve()`. Until now the
 * tool-call output went to the client exactly as the model wrote it: the
 * schema is what the model is *asked* to follow, not what it is *made* to
 * follow, and "avoid allergies" existed only as a line in the prompt. This
 * is the deterministic net behind the prompt, in the same family as
 * scan-food's `clampItems`:
 *
 * - structure and numbers are validated; a suggestion that fails is dropped,
 *   never clamped into a plausible-looking value and never repaired by
 *   inventing a missing field (missing stays missing);
 * - a suggestion whose name or ingredients match one of the user's
 *   allergies or disliked foods — compared after lowercasing and stripping
 *   Vietnamese diacritics, token by token — is dropped, never edited into a
 *   different dish;
 * - if everything is dropped, the result is empty with a reason, so the UI
 *   can say so plainly instead of the server inventing a replacement meal.
 *
 * The profile stores the eight common allergies as canonical English
 * categories ("Fish", "Dairy", … — `Profile.swift` `FoodPreferences`), with
 * legacy accounts still holding the vi/es labels ("Hải sản", "Lácteos"), while
 * the model answers in the user's language. A literal match would therefore
 * miss almost everything, so each canonical category and legacy label
 * expands to a vi/en/es synonym set (`ALLERGEN_SYNONYMS`) before matching.
 * Custom allergies the user typed match literally, as before.
 *
 * Limits, stated plainly: this matches the words the model actually wrote,
 * plus the synonym sets below. A hidden ingredient the model did not name
 * and no synonym covers is not caught, and diacritic stripping makes some
 * distinct Vietnamese words collide ("cá" fish / "cà" in "cà chua" tomato;
 * "sữa dừa" coconut milk and "sữa đậu nành" soy milk match Dairy through
 * "sữa"), which errs toward dropping a safe dish rather than showing a
 * risky one. Nothing here may be presented to the user as "allergen-free".
 *
 * Tách khỏi `index.ts` để test lái thẳng. Món dính allergen/disliked bị
 * loại, không sửa; số phi lý bị loại, không clamp; thiếu trường thì giữ
 * thiếu. Khớp chuỗi có giới hạn nguyên liệu ẩn — không hứa allergen-free.
 */

/** The prompt asks for 3 meals; more than that is not an answer to it. */
export const MAX_SUGGESTIONS = 3;
/** Raw entries examined before giving up — bounds work on a runaway reply. */
const MAX_RAW = 12;
/** One suggested meal, not a day of eating. */
export const MAX_MEAL_KCAL = 3_000;
/** No single macro in one meal plausibly exceeds this. */
export const MAX_MEAL_MACRO_G = 500;
const MAX_NAME_CHARS = 120;
const MAX_DESCRIPTION_CHARS = 300;
const MAX_INGREDIENTS = 30;
const MAX_INGREDIENT_CHARS = 120;
/** Longer than a day of cooking is not a prep time. */
const MAX_PREP_MIN = 1_440;
/**
 * Entries examined per restriction list; entries beyond the cap are not
 * filtered on. The cap exists only to bound work on a corrupt row: the
 * profile UI produces at most the eight canonical allergies plus typed
 * customs, and dislikes are one comma-separated field, so 128 is far above
 * anything a person can enter. An entry's own text is never truncated —
 * cutting it could cut the allergen itself off the end and wave a dish
 * through.
 */
const MAX_RESTRICTIONS = 128;

export interface Suggestion {
  name: string;
  description?: string;
  kcal: number;
  protein_g: number;
  carbs_g: number;
  fat_g: number;
  ingredients?: string[];
  prep_time_min?: number;
}

export type EmptyReason =
  | "model_returned_none"
  | "no_valid_suggestions"
  | "all_filtered_by_restrictions";

export interface CleanResult {
  suggestions: Suggestion[];
  /** Why the list is empty; `null` when it is not. */
  empty_reason: EmptyReason | null;
  /** Counts only — restriction names never leave this function. */
  dropped_invalid: number;
  dropped_restricted: number;
}

/**
 * A number the app is willing to treat as a measurement, or `null`.
 * Same rule as scan-food's `measured`: `Number(v)` alone turns `null`, `""`
 * and `[]` into a finite `0`, so a missing macro would arrive as a measured
 * zero. Only a number, or a string that is entirely a number, counts.
 */
function measured(v: unknown, max: number): number | null {
  const n =
    typeof v === "number" ? v
    : typeof v === "string" && v.trim() !== "" ? Number(v)
    : NaN;
  if (!Number.isFinite(n) || n < 0 || n > max) return null;
  return Math.round(n * 10) / 10;
}

/**
 * Whether kcal and macros can describe the same meal. Mirrors scan-food's
 * `nutritionConsistent` without fibre/serving (a suggestion carries neither):
 * energy is roughly 4·protein + 4·carbs + 9·fat, with wide tolerance for
 * fibre and label rounding. Only the impossible is rejected — macros
 * claiming far more energy than the meal contains, or a large kcal figure
 * the macros cannot account for at all.
 */
function macrosConsistent(kcal: number, protein: number, carbs: number, fat: number): boolean {
  const macroKcal = 4 * protein + 4 * carbs + 9 * fat;
  if (macroKcal > kcal * 1.4 + 40) return false;
  if (kcal > 300 && macroKcal < kcal * 0.3) return false;
  return true;
}

/**
 * Comparison form of a food name: lowercase, Vietnamese diacritics stripped
 * ("đậu phộng" → "dau phong"), punctuation as token boundaries, and a light
 * English plural fold ("peanuts" → "peanut") so a restriction written in
 * one number still matches an ingredient written in the other.
 */
export function normalizeFoodTokens(text: string): string[] {
  const folded = text
    .toLowerCase()
    .replaceAll("đ", "d")
    .normalize("NFD")
    .replace(/[\u0300-\u036f]/g, "");
  return folded
    .split(/[^a-z0-9]+/)
    .filter((t) => t !== "")
    .map((t) =>
      t.length > 4 && t.endsWith("ies") ? `${t.slice(0, -3)}y`
      // Spanish: camarones → camarón (camaron), nueces → nuez
      : t.length > 5 && t.endsWith("ones") ? t.slice(0, -2)
      : t.length > 4 && t.endsWith("ces") ? `${t.slice(0, -3)}z`
      // tomatoes → tomato, peaches → peach, dishes → dish
      : t.length > 4 && /(?:o|ch|sh|ss|x|z)es$/.test(t) ? t.slice(0, -2)
      : t.length > 3 && t.endsWith("s") && !t.endsWith("ss") ? t.slice(0, -1)
      : t
    );
}

/**
 * The eight canonical allergy categories the profile stores, keyed by every
 * stored form — canonical English plus the legacy vi/es labels
 * (`Profile.swift` `FoodPreferences.allergies`) — each expanding to the
 * vi/en/es words a suggestion might actually use for that allergen,
 * including common derived forms (fish sauce, mayonnaise, soy sauce).
 * Keys and synonyms are written naturally and normalised at load, so the
 * table stays readable next to the client's labels. This is a safety net,
 * not a taxonomy: it errs toward dropping, and a food it does not name is
 * not thereby safe.
 */
const ALLERGEN_SYNONYMS: Record<string, string[]> = {
  // Dairy / Sữa / Lácteos — "sữa dừa" (coconut milk) and "sữa đậu nành"
  // (soy milk) match through "sữa" and are dropped too; see header limits.
  dairy: [
    "dairy", "sữa", "phô mai", "sữa chua", "bơ sữa", "kem sữa", "whey",
    "casein", "lactose", "milk", "cheese", "yogurt", "yoghurt", "butter",
    "cream", "custard", "lácteos", "leche", "queso", "yogur",
    "mantequilla", "crema",
  ],
  // Peanuts / Đậu phộng / Cacahuetes ("cacahuate" is the Mexican spelling)
  peanut: [
    "peanut", "đậu phộng", "lạc", "cacahuete", "cacahuate", "maní",
  ],
  // Tree nuts / Hạt cây / Frutos secos — bare "hạt" is not included: it
  // would drop chia seeds and every other seed with it.
  "tree nut": [
    "tree nut", "nut", "hạnh nhân", "óc chó", "hạt điều", "hạt dẻ",
    "hạt phỉ", "mắc ca", "macadamia", "hồ đào", "almond", "walnut",
    "cashew", "pistachio", "hazelnut", "pecan", "chestnut", "almendra",
    "nuez", "anacardo", "pistacho", "avellana", "castaña",
  ],
  // Eggs / Trứng / Huevos
  egg: [
    "egg", "trứng", "lòng đỏ", "mayonnaise", "mayo", "albumin", "custard",
    "huevo", "mayonesa",
  ],
  // Soy / Đậu nành / Soja — bare "tương" is not included: "tương ớt" is
  // chilli sauce, not soy; the soy forms are named instead.
  soy: [
    "soy", "đậu nành", "đậu hũ", "đậu phụ", "tàu hũ", "nước tương",
    "tương đậu", "xì dầu", "tofu", "tempeh", "edamame", "miso", "soja",
  ],
  // Wheat / Lúa mì / Trigo — bare "mì" is not included (rice noodles are
  // "mì gạo") and bare "pan" is not either: in English it is the cookware
  // in "pan-seared" and "sheet pan", which the description scan would drop
  // wholesale; the Spanish wheat breads are named as phrases instead.
  // "flour"/"harina" also match rice flour ("harina de arroz") — dropped
  // too, the accepted err-toward-dropping cost.
  wheat: [
    "wheat", "bột mì", "lúa mì", "bánh mì", "bánh bao", "mì ống", "mì ý",
    "pasta", "spaghetti", "couscous", "bulgur", "seitan", "gluten",
    "bread", "flour", "trigo", "harina", "pan integral", "pan dulce",
  ],
  // Shellfish / Hải sản / Mariscos — bare "sò" is not included: stripped
  // of diacritics it collides with "sô" in "sô cô la" (chocolate).
  shellfish: [
    "shellfish", "hải sản", "tôm", "cua", "ghẹ", "ốc", "nghêu", "ngao", "hàu",
    "sò điệp", "sò huyết", "sò lông", "mực", "bạch tuộc", "ruốc",
    "shrimp", "prawn", "crab", "lobster", "clam", "oyster", "mussel",
    "scallop", "squid", "octopus", "marisco", "camarón", "gamba",
    "cangrejo", "langosta", "almeja", "ostra", "mejillón", "calamar",
    "pulpo",
  ],
  // Fish / Cá / Pescado — "cá" also matches "cà" (cà chua, cà tím) once
  // diacritics are stripped; dropping those dishes is the accepted cost.
  fish: [
    "fish", "cá", "cá hồi", "cá ngừ", "cá thu", "cá basa", "cá trê",
    "cá rô", "cá chép", "cá trích", "cá mòi", "cá cơm", "nước mắm",
    "salmon", "tuna", "mackerel", "sardine", "anchovy", "cod", "trout",
    "tilapia", "catfish",
    "pescado", "salmón", "atún", "sardina", "anchoa", "bacalao", "trucha",
  ],
};

/** Stored form (normalised, space-joined) → canonical key above. */
const ALLERGEN_ALIASES: Record<string, string> = {
  dairy: "dairy", sua: "dairy", lacteo: "dairy",
  peanut: "peanut", "dau phong": "peanut", cacahuete: "peanut",
  "tree nut": "tree nut", "hat cay": "tree nut", "fruto seco": "tree nut",
  egg: "egg", trung: "egg", huevo: "egg",
  soy: "soy", "dau nanh": "soy", soja: "soy",
  wheat: "wheat", "lua mi": "wheat", trigo: "wheat",
  shellfish: "shellfish", "hai san": "shellfish", marisco: "shellfish",
  fish: "fish", ca: "fish", pescado: "fish",
};

const SYNONYM_PHRASES: Record<string, string[][]> = Object.fromEntries(
  Object.entries(ALLERGEN_SYNONYMS).map(([key, words]) => [
    key,
    words.map(normalizeFoodTokens).filter((t) => t.length > 0),
  ]),
);

/**
 * The user's allergies + disliked foods as token phrases. A profile entry
 * may itself list several foods ("tôm, cua", "sữa / dairy"); each part is
 * an alternative that matches on its own, and a part that names one of the
 * eight canonical categories (in any stored language) expands to that
 * category's synonym set. A parenthetical is a note about the entry, not
 * another food — "đậu phộng (rang)" restricts peanuts, not everything
 * roasted — so it is removed rather than split into a restriction of its
 * own. Non-string or empty entries carry no restriction and are ignored —
 * the columns are `text[]`, so anything else is not data this filter can
 * act on.
 */
function restrictionPhrases(allergies: unknown, disliked: unknown): string[][] {
  const phrases: string[][] = [];
  for (const list of [allergies, disliked]) {
    if (!Array.isArray(list)) continue;
    for (const entry of list.slice(0, MAX_RESTRICTIONS)) {
      if (typeof entry !== "string") continue;
      // Also an unclosed note ("đậu phộng (rang"): everything from "(" on
      // is note, or the restriction would only match the noted form.
      const withoutNotes = entry.replace(/\([^)]*(\)|$)/g, " ");
      for (const part of withoutNotes.split(/[,;/|]/)) {
        const tokens = normalizeFoodTokens(part);
        if (tokens.length === 0) continue;
        const canonical = ALLERGEN_ALIASES[tokens.join(" ")];
        if (canonical) phrases.push(...SYNONYM_PHRASES[canonical]);
        else phrases.push(tokens);
      }
    }
  }
  return phrases;
}

/**
 * Whether a profile read failed in a way that leaves the user's
 * restrictions unknown. `.single()` reports "no row" as PGRST116 — a user
 * who has not finished onboarding genuinely has no restrictions on file,
 * and suggestions proceed as they always have. Any other error means the
 * allergies could not be read, and returning unfiltered suggestions would
 * silently drop the safety net; the caller fails closed instead.
 */
export function profileRestrictionsUnavailable(error: unknown): boolean {
  if (!error || typeof error !== "object") return false;
  return (error as { code?: unknown }).code !== "PGRST116";
}

/** Whether `phrase` appears as consecutive tokens in `haystack`. */
function phraseIn(phrase: string[], haystack: string[]): boolean {
  if (phrase.length > haystack.length) return false;
  outer: for (let i = 0; i + phrase.length <= haystack.length; i++) {
    for (let j = 0; j < phrase.length; j++) {
      if (haystack[i + j] !== phrase[j]) continue outer;
    }
    return true;
  }
  return false;
}

function cleanText(v: unknown, max: number): string | null {
  if (typeof v !== "string") return null;
  const text = v.replace(/\s+/g, " ").trim();
  return text !== "" && text.length <= max ? text : null;
}

/**
 * Validate the model's suggestions and drop any that match the user's
 * allergies or disliked foods. Fields are rebuilt one by one — anything the
 * model added beyond the schema does not reach the client, and an optional
 * field the model omitted stays omitted rather than becoming `""`, `[]` or
 * `0`. The one exception is safety: when the user has restrictions and a
 * suggestion names no ingredients, there is nothing to check the
 * ingredients against, so the suggestion is dropped instead of trusted.
 */
export function cleanSuggestions(
  raw: unknown,
  restrictions: { allergies?: unknown; disliked_foods?: unknown },
): CleanResult {
  const phrases = restrictionPhrases(restrictions.allergies, restrictions.disliked_foods);
  const out: Suggestion[] = [];
  const seenNames = new Set<string>();
  let droppedInvalid = 0;
  let droppedRestricted = 0;

  const rows = Array.isArray(raw) ? raw.slice(0, MAX_RAW) : [];
  for (const row of rows) {
    if (out.length >= MAX_SUGGESTIONS) break;
    if (!row || typeof row !== "object") { droppedInvalid++; continue; }
    const f = row as Record<string, unknown>;

    const name = cleanText(f.name, MAX_NAME_CHARS);
    const kcal = measured(f.kcal, MAX_MEAL_KCAL);
    const protein_g = measured(f.protein_g, MAX_MEAL_MACRO_G);
    const carbs_g = measured(f.carbs_g, MAX_MEAL_MACRO_G);
    const fat_g = measured(f.fat_g, MAX_MEAL_MACRO_G);
    if (!name || kcal === null || kcal <= 0 ||
        protein_g === null || carbs_g === null || fat_g === null ||
        !macrosConsistent(kcal, protein_g, carbs_g, fat_g)) {
      droppedInvalid++;
      continue;
    }

    /* Optional fields: absent stays absent, present-but-malformed drops the
       suggestion. Stripping a malformed ingredient instead could strip the
       allergen itself and wave the dish through. */
    let description: string | undefined;
    if (f.description !== undefined) {
      if (typeof f.description !== "string" ||
          f.description.trim().length > MAX_DESCRIPTION_CHARS) {
        droppedInvalid++;
        continue;
      }
      // An empty description is a missing one, not a malformed one.
      description = cleanText(f.description, MAX_DESCRIPTION_CHARS) ?? undefined;
    }
    let ingredients: string[] | undefined;
    if (f.ingredients !== undefined) {
      if (!Array.isArray(f.ingredients) || f.ingredients.length > MAX_INGREDIENTS) {
        droppedInvalid++;
        continue;
      }
      const cleaned: string[] = [];
      let malformed = false;
      for (const ing of f.ingredients) {
        // An empty entry names nothing and can hide nothing; a non-string
        // or overlong one is an ingredient this filter cannot read.
        if (typeof ing === "string" && ing.trim() === "") continue;
        const c = cleanText(ing, MAX_INGREDIENT_CHARS);
        if (c === null) { malformed = true; break; }
        cleaned.push(c);
      }
      if (malformed) { droppedInvalid++; continue; }
      if (cleaned.length > 0) ingredients = cleaned;
    }
    let prep_time_min: number | undefined;
    if (f.prep_time_min !== undefined) {
      const p = measured(f.prep_time_min, MAX_PREP_MIN);
      if (p === null) { droppedInvalid++; continue; }
      prep_time_min = Math.round(p);
    }

    if (phrases.length > 0) {
      if (!ingredients) { droppedRestricted++; continue; }
      /* Name, ingredients and description: the client displays all three,
         so an allergen named only in the description ("sốt tôm" over a
         plain ingredient list) is still a suggestion containing it. */
      const haystacks = [name, ...ingredients, ...(description ? [description] : [])]
        .map(normalizeFoodTokens);
      if (phrases.some((p) => haystacks.some((h) => phraseIn(p, h)))) {
        droppedRestricted++;
        continue;
      }
    }

    const nameKey = normalizeFoodTokens(name).join(" ");
    if (seenNames.has(nameKey)) { droppedInvalid++; continue; }
    seenNames.add(nameKey);

    out.push({
      name,
      ...(description !== undefined ? { description } : {}),
      kcal,
      protein_g,
      carbs_g,
      fat_g,
      ...(ingredients !== undefined ? { ingredients } : {}),
      ...(prep_time_min !== undefined ? { prep_time_min } : {}),
    });
  }

  const empty_reason: EmptyReason | null = out.length > 0 ? null
    : rows.length === 0 ? "model_returned_none"
    : droppedRestricted > 0 && droppedInvalid === 0 ? "all_filtered_by_restrictions"
    : "no_valid_suggestions";
  return {
    suggestions: out,
    empty_reason,
    dropped_invalid: droppedInvalid,
    dropped_restricted: droppedRestricted,
  };
}
