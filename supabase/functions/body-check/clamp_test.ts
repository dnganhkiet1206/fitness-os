import { assertEquals } from "https://deno.land/std@0.168.0/testing/asserts.ts";
import { clampBody, NOTE_MAX, num, rejection } from "./clamp.ts";

/**
 * `clampBody`: the only gate between a model's guess and a row in `body_checks`
 * (Master Audit 28/11, P2-02 — body-check had no test). The interval the app
 * shows must always contain the estimate, be at least 2 points wide (a photo
 * is not more precise than that), at most 12, and stay inside 3–60 %.
 */

/** A photo that passes every question. */
const good = {
  subject: "real_person", people: 1, torso: "shoulders_to_hips", coverage: "skin_or_fitted", quality: "clear",
  confidence: "medium", body_fat_pct: 18,
};
const ok = (over: Record<string, unknown>) => clampBody({ ...good, ...over });

Deno.test("each reason for refusing is told apart", () => {
  assertEquals(rejection(good), null);
  const cases: [Record<string, unknown>, string][] = [
    [{ subject: "drawing_or_cartoon" }, "not_real"],
    [{ subject: "rendered_or_game" }, "not_real"],
    [{ subject: "statue_or_doll" }, "not_real"],
    [{ subject: "animal" }, "no_person"],
    [{ subject: "other" }, "no_person"],
    [{ people: 2 }, "many_people"],
    [{ torso: "partly_cut_off" }, "partial"],
    [{ torso: "not_visible" }, "partial"],
    [{ coverage: "loose" }, "covered"],
    [{ coverage: "heavy" }, "covered"],
    [{ quality: "poor" }, "unclear"],
    [{ confidence: "low" }, "unclear"],
  ];
  for (const [over, why] of cases) {
    assertEquals(rejection({ ...good, ...over }), why, JSON.stringify(over));
    assertEquals(ok(over), null, "a refused photo writes nothing");
  }
});

Deno.test("a missing or unknown answer refuses: it never becomes an estimate", () => {
  for (const key of ["subject", "people", "torso", "coverage", "quality", "confidence", "body_fat_pct"]) {
    const { [key]: _, ...rest } = good as Record<string, unknown>;
    assertEquals(clampBody(rest), null, `without ${key}`);
    assertEquals(ok({ [key]: "sure" }), null, `${key}: unknown word`);
  }
  assertEquals(clampBody(null), null);
  assertEquals(clampBody("nope"), null);
  assertEquals(clampBody({ is_body_photo: true, body_fat_pct: 18, confidence: "high" }), null); // câu trả lời kiểu cũ
});

Deno.test("estimate outside 3–60 % or not a number → nothing is written", () => {
  for (const pct of [2.9, 60.1, -5, 0, NaN, Infinity, "abc", "", null, undefined]) {
    assertEquals(ok({ body_fat_pct: pct }), null, `pct ${String(pct)}`);
  }
});

Deno.test("edges 3 and 60 are accepted, interval stays inside the range", () => {
  assertEquals(ok({ body_fat_pct: 3 }), { body_fat_pct: 3, body_fat_low: 3, body_fat_high: 6, confidence: "medium", note: "" });
  assertEquals(ok({ body_fat_pct: 60 }), { body_fat_pct: 60, body_fat_low: 57, body_fat_high: 60, confidence: "medium", note: "" });
});

Deno.test("a numeric string is read as the number", () => {
  assertEquals(ok({ body_fat_pct: "18.5", body_fat_low: "16", body_fat_high: "21" })?.body_fat_pct, 18.5);
  assertEquals(num(" 7 "), 7);
  assertEquals(num("  "), null);
});

Deno.test("no interval from the model → estimate ± 3", () => {
  const r = ok({ body_fat_pct: 20 });
  assertEquals([r?.body_fat_low, r?.body_fat_high], [17, 23]);
});

Deno.test("the interval always contains the estimate and is at least 2 points wide", () => {
  // model's interval sits entirely above the estimate
  let r = ok({ body_fat_pct: 20, body_fat_low: 25, body_fat_high: 30 });
  assertEquals([r?.body_fat_low, r?.body_fat_high], [19, 30]);
  // entirely below
  r = ok({ body_fat_pct: 20, body_fat_low: 10, body_fat_high: 15 });
  assertEquals([r?.body_fat_low, r?.body_fat_high], [10, 21]);
  // narrower than 2 points
  r = ok({ body_fat_pct: 20, body_fat_low: 19.5, body_fat_high: 20.5 });
  assertEquals([r?.body_fat_low, r?.body_fat_high], [19, 21]);
  // inverted
  r = ok({ body_fat_pct: 20, body_fat_low: 24, body_fat_high: 16 });
  assertEquals([r?.body_fat_low, r?.body_fat_high], [19, 21]);
});

Deno.test("a range wider than 12 points is a guess → refused, not narrowed", () => {
  assertEquals(rejection({ ...good, body_fat_pct: 20, body_fat_low: 2, body_fat_high: 40 }), "unclear");
  assertEquals(rejection({ ...good, body_fat_pct: 20, body_fat_low: 14, body_fat_high: 26 }), null);
  // 12 điểm nhưng số giữa nằm ngoài: kéo ra cho bao số giữa thì quá rộng → về ± 6
  const r = ok({ body_fat_pct: 30, body_fat_low: 14, body_fat_high: 26 });
  assertEquals([r?.body_fat_low, r?.body_fat_high], [24, 36]);
});

Deno.test("property: for every accepted estimate the stored interval is sane", () => {
  const seeds = [-10, 0, 1, 2.5, 3, 7.77, 18, 33.3, 59.9, 60, 75];
  for (const pct of [3, 4, 10.25, 18.44, 30, 45.55, 57, 59, 60]) {
    for (const low of seeds) {
      for (const high of seeds) {
        const r = ok({ body_fat_pct: pct, body_fat_low: low, body_fat_high: high });
        if (!r) {
          if (Math.abs(high - low) <= 12) throw new Error(`refused a usable range: ${pct} ${low} ${high}`);
          continue;
        }
        const w = r.body_fat_high - r.body_fat_low;
        const tag = JSON.stringify({ pct, low, high, r });
        if (!(r.body_fat_low <= r.body_fat_pct && r.body_fat_pct <= r.body_fat_high)) throw new Error(`not containing: ${tag}`);
        if (!(r.body_fat_low >= 3 && r.body_fat_high <= 60)) throw new Error(`out of range: ${tag}`);
        if (!(w <= 12.0001)) throw new Error(`too wide: ${tag}`);
        if (!(w >= 2 - 0.0001 || r.body_fat_low === 3 || r.body_fat_high === 60)) throw new Error(`too narrow: ${tag}`);
      }
    }
  }
});

Deno.test("rounded to one decimal", () => {
  const r = ok({ body_fat_pct: 18.46, body_fat_low: 15.44, body_fat_high: 21.06 });
  assertEquals([r?.body_fat_pct, r?.body_fat_low, r?.body_fat_high], [18.5, 15.4, 21.1]);
});

Deno.test("confidence kept; note trimmed and capped", () => {
  assertEquals(ok({ body_fat_pct: 20, confidence: "high" })?.confidence, "high");
  assertEquals(ok({ body_fat_pct: 20, note: "  ánh sáng tốt  " })?.note, "ánh sáng tốt");
  assertEquals(ok({ body_fat_pct: 20, note: "x".repeat(1000) })?.note.length, NOTE_MAX);
  assertEquals(ok({ body_fat_pct: 20, note: 42 })?.note, "");
});
