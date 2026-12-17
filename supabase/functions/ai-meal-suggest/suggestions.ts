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
 * Limits, stated plainly: this matches the words the model actually wrote.
 * A hidden ingredient the model did not name (fish inside "nước mắm" when
 * the allergy is "cá") is not caught, and diacritic stripping makes some
 * distinct Vietnamese words collide ("cá" fish / "cà" in "cà chua" tomato),
 * which errs toward dropping a safe dish rather than showing a risky one.
 * Nothing here may be presented to the user as "allergen-free".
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
const MAX_RESTRICTIONS = 32;
const MAX_RESTRICTION_CHARS = 80;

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
      : t.length > 3 && t.endsWith("s") && !t.endsWith("ss") ? t.slice(0, -1)
      : t
    );
}

/**
 * The user's allergies + disliked foods as token phrases. A profile entry
 * may itself list several foods ("tôm, cua", "sữa / dairy"); each part is
 * an alternative that matches on its own. Non-string or empty entries carry
 * no restriction and are ignored — the columns are `text[]`, so anything
 * else is not data this filter can act on.
 */
function restrictionPhrases(allergies: unknown, disliked: unknown): string[][] {
  const phrases: string[][] = [];
  for (const list of [allergies, disliked]) {
    if (!Array.isArray(list)) continue;
    for (const entry of list.slice(0, MAX_RESTRICTIONS)) {
      if (typeof entry !== "string") continue;
      for (const part of entry.slice(0, MAX_RESTRICTION_CHARS).split(/[,;/()|]/)) {
        const tokens = normalizeFoodTokens(part);
        if (tokens.length > 0) phrases.push(tokens);
      }
    }
  }
  return phrases;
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
      const haystacks = [name, ...ingredients].map(normalizeFoodTokens);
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
