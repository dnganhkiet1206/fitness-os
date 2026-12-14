/**
 * Câu trả lời của model → chỉ những mục an toàn để hiện. Hỏng / sai kiểu / ngoài
 * dải thì BỎ, không sửa: một số cân sai còn tệ hơn không có số.
 */
export type Parsed = { items: Record<string, unknown>[]; otherDay: string[]; unclear: string[] };

const KINDS = new Set(["run", "walk", "cycle", "swim", "yoga", "gym", "other"]);
const SLOTS = new Set(["breakfast", "lunch", "dinner", "snack"]);
const clock = (v: unknown) => (typeof v === "string" && /^([01]?\d|2[0-3]):[0-5]\d$/.test(v) ? v : null);
const int = (v: unknown, lo: number, hi: number) =>
  typeof v === "number" && Number.isFinite(v) && v >= lo && v <= hi ? Math.round(v) : null;
const num = (v: unknown, lo: number, hi: number) =>
  typeof v === "number" && Number.isFinite(v) && v >= lo && v <= hi ? v : null;
const text = (v: unknown, max = 80) =>
  typeof v === "string" && v.trim().length > 0 ? v.trim().slice(0, max) : null;

export function cleanParse(raw: string): Parsed {
  const out: Parsed = { items: [], otherDay: [], unclear: [] };
  let p: unknown;
  try {
    p = JSON.parse(raw.trim().replace(/^```(?:json)?/, "").replace(/```$/, ""));
  } catch {
    return out;
  }
  if (!p || typeof p !== "object") return out;
  const o = p as Record<string, unknown>;
  const strings = (v: unknown) => (Array.isArray(v) ? v.map((s) => text(s, 120)).filter((s): s is string => !!s).slice(0, 6) : []);
  out.otherDay = strings(o.otherDay);
  out.unclear = strings(o.unclear);
  for (const it of Array.isArray(o.items) ? o.items.slice(0, 12) : []) {
    if (!it || typeof it !== "object") continue;
    const i = it as Record<string, unknown>;
    switch (i.type) {
      case "sleep": {
        const bed = clock(i.bed), wake = clock(i.wake), minutes = int(i.minutes, 30, 16 * 60);
        if (bed || wake || minutes) out.items.push({ type: "sleep", bed, wake, minutes });
        break;
      }
      case "water":
        out.items.push({ type: "water", ml: i.ml == null ? null : int(i.ml, 50, 5000) });
        break;
      case "weight": {
        const kg = num(i.kg, 20, 400);
        if (kg) out.items.push({ type: "weight", kg: Math.round(kg * 10) / 10 });
        break;
      }
      case "workout":
        if (typeof i.kind === "string" && KINDS.has(i.kind)) {
          out.items.push({ type: "workout", kind: i.kind, minutes: int(i.minutes, 1, 600) });
        }
        break;
      case "meals_like_yesterday":
      case "meals_as_planned":
      case "workout_as_planned":
        if (!out.items.some((x) => x.type === i.type)) out.items.push({ type: i.type });
        break;
      case "meal": {
        const foods = (Array.isArray(i.foods) ? i.foods : []).slice(0, 10).flatMap((f) => {
          if (!f || typeof f !== "object") return [];
          const r = f as Record<string, unknown>;
          const name = text(r.name);
          if (!name) return [];
          return [{
            name: name.toLowerCase(), servings: num(r.servings, 0.1, 20) ?? 1,
            unit: text(r.unit, 20), grams: num(r.grams, 1, 3000),
          }];
        });
        if (foods.length) {
          out.items.push({ type: "meal", slot: typeof i.slot === "string" && SLOTS.has(i.slot) ? i.slot : null, foods });
        }
        break;
      }
    }
  }
  return out;
}

/**
 * Ngữ cảnh app gửi kèm (19/10: "áp dụng AI để suy đoán câu chat tốt hơn") — chỉ
 * giữ đúng hình, cắt độ dài: không để một client lạ nhồi prompt.
 */
export function readContext(raw: unknown): Record<string, unknown> | null {
  if (!raw || typeof raw !== "object") return null;
  const r = raw as Record<string, unknown>;
  const names = (v: unknown, n: number) =>
    Array.isArray(v) ? v.map((s) => text(s, 60)).filter((s): s is string => !!s).slice(0, n) : [];
  const out: Record<string, unknown> = {};
  const recent = names(r.recentFoods, 40);
  if (recent.length) out.recentFoods = recent;
  const plan = names(r.planToday, 20);
  if (plan.length) out.planToday = plan;
  const w = text(r.workoutPlan, 60);
  if (w) out.workoutPlan = w;
  if (r.usualSleep && typeof r.usualSleep === "object") {
    const s = r.usualSleep as Record<string, unknown>;
    const bed = clock(s.bed), wake = clock(s.wake);
    if (bed && wake) out.usualSleep = { bed, wake };
  }
  if (r.weightUnit === "kg" || r.weightUnit === "lb") out.weightUnit = r.weightUnit;
  return Object.keys(out).length ? out : null;
}

/**
 * Nutrition estimate for one typed description ("Tự nhập món", 14/12/2026).
 *
 * The model's answer reduced to what the manual-entry form may prefill: a dish name, a portion
 * phrase and kcal / protein / carbs / fat for the WHOLE description. Anything missing, non-numeric
 * or out of range turns the whole answer into `unclear`: a half-filled guess is worse than asking
 * the person to describe the food better. The app re-checks every number against its own bounds.
 *
 * Ước lượng dinh dưỡng cho một mô tả gõ tay. Thiếu / hỏng / ngoài dải → `unclear` (app bảo người
 * dùng mô tả kỹ hơn), không điền nửa vời.
 */
export type Estimate =
  | { mode: "estimate"; status: "ok"; name: string; portion: string | null; kcal: number; protein_g: number; carbs_g: number; fat_g: number }
  | { mode: "estimate"; status: "unclear" };

const UNCLEAR: Estimate = { mode: "estimate", status: "unclear" };

export function cleanEstimate(raw: string): Estimate {
  let p: unknown;
  try {
    p = JSON.parse(raw.trim().replace(/^```(?:json)?/, "").replace(/```$/, ""));
  } catch {
    return UNCLEAR;
  }
  if (!p || typeof p !== "object") return UNCLEAR;
  const o = p as Record<string, unknown>;
  if (o.status !== "ok") return UNCLEAR;
  const name = text(o.name, 80);
  const kcal = num(o.kcal, 1, 5000);
  const protein = num(o.protein_g, 0, 500);
  const carbs = num(o.carbs_g, 0, 800);
  const fat = num(o.fat_g, 0, 400);
  if (!name || kcal == null || protein == null || carbs == null || fat == null) return UNCLEAR;
  // Macros that cannot add up to the stated energy (4/4/9 kcal per gram, wide tolerance) mean
  // the model invented one of the numbers.
  const fromMacros = protein * 4 + carbs * 4 + fat * 9;
  if (fromMacros > kcal * 1.6 + 30 || fromMacros < kcal * 0.4 - 30) return UNCLEAR;
  const r = (x: number) => Math.round(x);
  return {
    mode: "estimate", status: "ok", name, portion: text(o.portion, 60),
    kcal: r(kcal), protein_g: r(protein), carbs_g: r(carbs), fat_g: r(fat),
  };
}
