import { cleanBox } from "./box.ts";

/**
 * scan-food: the model's items, reduced to ones worth writing into a diary.
 *
 * Split out of `index.ts` (16/12/2026 nutrition scanner audit) so Deno tests
 * can drive it directly — importing `index.ts` starts `serve()`. This is the
 * boundary between a model's guess and a number the rest of the app treats
 * as fact: daily totals, macro rings, readiness and adaptive TDEE all read
 * what passes here.
 *
 * Tách khỏi `index.ts` để test lái thẳng; đây là cổng giữa số model đoán và
 * số app coi là thật.
 */

/**
 * What a single food item may plausibly be.
 *
 * These are `lib/plausible.ts`'s `meal_kcal` and `macro_g` bounds, restated
 * because an edge function cannot import from the app. `tools/ai-coach.mjs`
 * asserts the two agree, so a change on either side that forgets the other
 * fails rather than drifts.
 */
export const ITEM_MAX_KCAL = 10_000;
export const ITEM_MAX_MACRO_G = 2_000;
/** A serving heavier than this is not one item on a plate. */
export const ITEM_MAX_SERVING_G = 5_000;
/** More than this in one photo is not a meal being logged. */
export const MAX_ITEMS = 20;
/** A portion description is a short phrase ("1 tô vừa, ~450 g"), not prose. */
export const MAX_PORTION_CHARS = 60;
/** A canonical English name / brand is a short phrase, not prose (NUT-03). */
export const MAX_CANONICAL_CHARS = 120;
export const MAX_BRAND_CHARS = 80;
const CONFIDENCE = new Set(["high", "medium", "low"]);

/**
 * The model's canonical English name for USDA matching (NUT-03), or `""`.
 *
 * FDC is English; a Vietnamese or Spanish display name searched verbatim
 * almost never matched, so enrichment was dead for the app's main users.
 * The canonical name is a search key, never display text, and it is only
 * trusted as one when it is plain ASCII words: a model that returns the
 * Vietnamese name again (or prose, or markup) has not provided a key, and
 * the field is dropped rather than searched — the item itself, with its AI
 * estimate, is untouched either way.
 */
export function cleanCanonical(v: unknown): string {
  if (typeof v !== "string") return "";
  const s = v.replace(/\s+/g, " ").trim().slice(0, MAX_CANONICAL_CHARS);
  if (!/^[\x20-\x7e]+$/.test(s) || !/[a-zA-Z]{2,}/.test(s)) return "";
  return s;
}

/**
 * The brand the model read off packaging (NUT-03), or `""`. One short line;
 * accents are kept (brands carry them). Absent means no packaging was
 * identified — never guessed here.
 */
export function cleanBrand(v: unknown): string {
  if (typeof v !== "string") return "";
  const s = v.replace(/[\u0000-\u001f\u007f]+/g, " ").replace(/\s+/g, " ").trim().slice(0, MAX_BRAND_CHARS);
  return /[\p{L}\p{N}]/u.test(s) ? s : "";
}

/**
 * A number the app is willing to treat as a measurement, or `null`.
 *
 * `Number(v)` alone is not the check it looks like: it turns `null`, `""` and
 * `[]` into a perfectly finite `0`, so a missing macro would have arrived in
 * the diary as a measured zero rather than as a reason to drop the item. Only
 * a number, or a string that is entirely a number, counts as one.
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
 * Whether kcal and macros can describe the same food.
 *
 * Energy is approximately 4·protein + 4·carbs + 9·fat, but the equality is
 * not exact and must not be enforced as one: fibre inside the carb figure
 * yields ~2 kcal/g, sugar alcohols less, alcohol adds ~7 kcal/g that no
 * macro here carries (a beer is ~150 kcal with ~13 g of carbs), and labels
 * round. What is rejected is only the impossible or the invented:
 *
 * - macro energy far above the stated kcal — the macros claim more energy
 *   than the food contains;
 * - a large kcal figure the macros cannot account for at all, beyond what
 *   alcohol could explain;
 * - macros that outweigh the serving itself, or an energy density above
 *   pure fat (~9.5 kcal/g with rounding slack).
 *
 * Items that fail are dropped, never clamped into plausible-looking values:
 * a missing item is visibly missing on the review screen, a quietly
 * corrected one is a wrong number wearing a plausible costume.
 */
export function nutritionConsistent(
  kcal: number, protein: number, carbs: number, fat: number, fiber: number, servingG: number,
  alcohol = 0,
): boolean {
  // Fibre is part of the carb figure on most labels and yields about half
  // the energy, so it is discounted rather than double-counted.
  const macroKcal = 4 * protein + 4 * Math.max(carbs - fiber, 0) + 2 * fiber + 9 * fat + 7 * alcohol;
  if (macroKcal > kcal * 1.4 + 40) return false;
  if (kcal > 300 && macroKcal < kcal * 0.3) return false;
  if (servingG > 0) {
    if (protein + carbs + fat + alcohol > servingG * 1.15 + 5) return false;
    if (kcal > servingG * 9.5 + 20) return false;
  }
  return true;
}

export function clampItems(raw: unknown): { items: unknown[] } {
  const items = Array.isArray((raw as { items?: unknown })?.items)
    ? ((raw as { items: unknown[] }).items)
    : [];
  const out: unknown[] = [];
  for (const it of items) {
    if (!it || typeof it !== "object") continue;
    const f = it as Record<string, unknown>;
    const food_name = typeof f.food_name === "string" ? f.food_name.trim().slice(0, 120) : "";
    if (!food_name) continue;
    const kcal = measured(f.kcal, ITEM_MAX_KCAL);
    if (kcal === null) continue;
    const protein_g = measured(f.protein_g, ITEM_MAX_MACRO_G);
    const carbs_g = measured(f.carbs_g, ITEM_MAX_MACRO_G);
    const fat_g = measured(f.fat_g, ITEM_MAX_MACRO_G);
    const fiber_g = measured(f.fiber_g, ITEM_MAX_MACRO_G);
    const serving_g = measured(f.serving_g, ITEM_MAX_SERVING_G);
    // Optional alcohol grams (R2): absent means none reported; present but
    // malformed drops the item like any other macro. Used only to validate
    // energy (7 kcal/g) — the diary model has no alcohol column yet.
    const alcohol_g = f.alcohol_g === undefined ? 0 : measured(f.alcohol_g, ITEM_MAX_MACRO_G);
    if (alcohol_g === null) continue;
    /* A macro that cannot be a measurement takes the item with it. Keeping the
       calories and dropping the protein would put an item in the diary whose
       macros do not describe it, which is worse than not having it. */
    if (protein_g === null || carbs_g === null || fat_g === null || fiber_g === null) continue;
    if (!nutritionConsistent(kcal, protein_g, carbs_g, fat_g, fiber_g, serving_g ?? 0, alcohol_g)) continue;
    /* Optional, added 05/12: how big the model thinks the portion is, in words,
       and how sure it is. Both are rebuilt here like every other field — a
       portion phrase is cut to one short line, a confidence outside the three
       words is dropped rather than guessed. An older app ignores both.
       A missing/implausible serving weight is uncertainty, not a zero: the
       item stays, but its confidence is forced low so the review screen
       asks the person to check it. */
    const portion_desc = typeof f.portion_desc === "string"
      ? f.portion_desc.replace(/\s+/g, " ").trim().slice(0, MAX_PORTION_CHARS)
      : "";
    let confidence = typeof f.confidence === "string" && CONFIDENCE.has(f.confidence) ? f.confidence : null;
    if (serving_g === null || serving_g === 0) confidence = "low";
    const box = cleanBox(f.box);
    const canonical_en = cleanCanonical(f.canonical_en);
    const brand = cleanBrand(f.brand);
    out.push({
      food_name,
      serving_g: serving_g ?? 0,
      kcal,
      protein_g,
      carbs_g,
      fat_g,
      fiber_g,
      ...(alcohol_g > 0 ? { alcohol_g } : {}),
      ...(portion_desc ? { portion_desc } : {}),
      ...(confidence ? { confidence } : {}),
      ...(box ? { box } : {}),
      // Search keys for USDA enrichment (NUT-03); canonical_en is stripped
      // before the response, brand stays as provenance for the client.
      ...(canonical_en ? { canonical_en } : {}),
      ...(brand ? { brand } : {}),
    });
    if (out.length >= MAX_ITEMS) break;
  }
  return { items: out };
}
