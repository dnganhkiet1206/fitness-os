/**
 * How much of a USDA record the returned nutrients describe.
 *
 * A branded record's declared serving is only a serving when its size and
 * unit agree with the nutrient basis (`per_100g` / `per_100ml`). A missing
 * size, an unusable size, or a unit we do not convert (oz, fl oz, …) must
 * never be dressed up as a 100 g serving the label never claimed: the
 * answer falls back to the per-100 basis itself, flagged
 * `servingKnown: false`, so the client can say "per 100 g/ml" plainly.
 * A unit that contradicts the basis (an ml-like unit on a per-100g record)
 * means the basis itself cannot be trusted, so there is no honest amount
 * to return at all.
 *
 * Khẩu phần chỉ là khẩu phần khi cỡ + đơn vị khớp basis; thiếu/lạ thì trả
 * số trên 100 g/ml kèm cờ chưa biết, không bịa khẩu phần 100 g.
 */

export interface ServingAmount {
  /** Amount the nutrients are scaled to, in `unit`. */
  amount: number;
  unit: "g" | "ml";
  /** True only when `amount` is the label's own declared serving. */
  servingKnown: boolean;
  basis: "per_100g" | "per_100ml";
}

const GRAM_UNITS = new Set(["g", "gram", "grams", "grm"]);
const ML_UNITS = new Set(["ml", "milliliter", "milliliters", "millilitre", "millilitres", "mlt"]);

function unitKind(unit: string | null): "g" | "ml" | null {
  if (!unit) return null;
  const u = unit.trim().toLowerCase();
  if (GRAM_UNITS.has(u)) return "g";
  if (ML_UNITS.has(u)) return "ml";
  return null;
}

/**
 * The amount for one USDA food, or `null` when the declared unit
 * contradicts the nutrient basis and no basis can be trusted.
 */
export function servingAmount(food: {
  servingSize: number | null;
  servingUnit: string | null;
  basis: "per_100g" | "per_100ml";
}): ServingAmount | null {
  const basisUnit = food.basis === "per_100ml" ? "ml" as const : "g" as const;
  const kind = unitKind(food.servingUnit);
  if (kind !== null && kind !== basisUnit) return null;
  const size = food.servingSize;
  if (kind === basisUnit && size !== null && Number.isFinite(size) && size > 0 && size <= 5_000) {
    return { amount: size, unit: basisUnit, servingKnown: true, basis: food.basis };
  }
  // No usable declared serving: the per-100 basis is the amount, and it
  // is labelled as exactly that — never as a serving.
  return { amount: 100, unit: basisUnit, servingKnown: false, basis: food.basis };
}
