import { assertEquals } from "jsr:@std/assert@1";
import { servingAmount } from "./serving.ts";

// Regression: a USDA record without a declared serving used to come back
// as serving_g 100, indistinguishable from a real 100 g serving.
Deno.test("serving: missing size is per-100, never an invented serving", () => {
  assertEquals(
    servingAmount({ servingSize: null, servingUnit: null, basis: "per_100g" }),
    { amount: 100, unit: "g", servingKnown: false, basis: "per_100g" },
  );
  assertEquals(
    servingAmount({ servingSize: 0, servingUnit: "g", basis: "per_100g" })?.servingKnown,
    false,
  );
  assertEquals(
    servingAmount({ servingSize: 9_999, servingUnit: "g", basis: "per_100g" })?.servingKnown,
    false,
  );
});

Deno.test("serving: declared size with matching unit is the serving", () => {
  assertEquals(
    servingAmount({ servingSize: 40, servingUnit: "g", basis: "per_100g" }),
    { amount: 40, unit: "g", servingKnown: true, basis: "per_100g" },
  );
  assertEquals(
    servingAmount({ servingSize: 330, servingUnit: "ml", basis: "per_100ml" }),
    { amount: 330, unit: "ml", servingKnown: true, basis: "per_100ml" },
  );
  // A real 100 g serving stays known — the flag, not the number, carries it.
  assertEquals(
    servingAmount({ servingSize: 100, servingUnit: "g", basis: "per_100g" })?.servingKnown,
    true,
  );
});

Deno.test("serving: unconverted units fall back to per-100, not grams", () => {
  // 1 oz must not be scaled as 1 g.
  assertEquals(
    servingAmount({ servingSize: 1, servingUnit: "oz", basis: "per_100g" }),
    { amount: 100, unit: "g", servingKnown: false, basis: "per_100g" },
  );
  assertEquals(
    servingAmount({ servingSize: 12, servingUnit: "fl oz", basis: "per_100ml" }),
    { amount: 100, unit: "ml", servingKnown: false, basis: "per_100ml" },
  );
  // Size without a unit is ambiguous, not grams by default.
  assertEquals(
    servingAmount({ servingSize: 40, servingUnit: null, basis: "per_100g" })?.servingKnown,
    false,
  );
});

Deno.test("serving: unit contradicting the basis has no honest amount", () => {
  assertEquals(
    servingAmount({ servingSize: 330, servingUnit: "ml", basis: "per_100g" }),
    null,
  );
  assertEquals(
    servingAmount({ servingSize: 40, servingUnit: "g", basis: "per_100ml" }),
    null,
  );
});
