/**
 * body-check: lời của model → con số được ghi vào `body_checks`.
 *
 * Tách khỏi `index.ts` (28/11, Master Audit P2-02) để test lái thẳng được: import `index.ts`
 * thì `serve()` chạy và mở cổng, nên `clampBody` — dù đã export "để test" — chưa từng được
 * test nào gọi. Logic giữ nguyên từng dòng.
 */

export const PCT_MIN = 3;
export const PCT_MAX = 60;
export const NOTE_MAX = 280;

export function num(v: unknown): number | null {
  const n = typeof v === "number" ? v : typeof v === "string" && v.trim() !== "" ? Number(v) : NaN;
  return Number.isFinite(n) ? n : null;
}

const round1 = (n: number) => Math.round(n * 10) / 10;
const clampPct = (n: number) => Math.min(PCT_MAX, Math.max(PCT_MIN, n));

/**
 * Why a photo gets no estimate. The app shows one sentence per reason, so the person knows what to change.
 *
 * Vì sao một ảnh không được ước tính; app nói đúng lý do để người dùng biết chụp lại thế nào.
 */
export type Rejection = "not_real" | "no_person" | "many_people" | "partial" | "covered" | "unclear";

export const SUBJECTS = ["real_person", "drawing_or_cartoon", "rendered_or_game", "statue_or_doll", "animal", "other"] as const;
export const TORSOS = ["shoulders_to_hips", "partly_cut_off", "not_visible"] as const;
export const COVERAGES = ["skin_or_fitted", "loose", "heavy"] as const;
export const QUALITIES = ["clear", "poor"] as const;

/**
 * Decides from the model's answers whether the photo may be estimated at all. The model only reports what it sees; this
 * code decides, and a missing or unknown answer counts as "no". A guess on a cartoon, half a body or a body under a
 * coat costs the person's trust, so refusing is always better than guessing.
 *
 * Kiệt 23/12: "chỉ nhận diện cơ thể thật, không nhận ảnh hoạt hình hay dáng người không hoàn chỉnh hay bị che quá nhiều
 * bởi quần áo, vì như vậy chỉ dự đoán và gây mất niềm tin". Model chỉ kể nó thấy gì; quyết định nằm ở đây, và câu nào
 * thiếu hay lạ thì tính là không đạt.
 */
export function rejection(raw: unknown): Rejection | null {
  const r = (raw ?? {}) as Record<string, unknown>;
  if (r.subject === "animal" || r.subject === "other") return "no_person";
  if (r.subject === "drawing_or_cartoon" || r.subject === "rendered_or_game" || r.subject === "statue_or_doll") return "not_real";
  if (r.subject !== "real_person") return "unclear";
  const people = num(r.people);
  if (people !== null && people > 1) return "many_people";
  if (r.torso !== "shoulders_to_hips") return "partial";
  if (r.coverage !== "skin_or_fitted") return "covered";
  if (people !== 1 || r.quality !== "clear") return "unclear";
  // Độ tin thấp nghĩa là model đang đoán.
  if (r.confidence !== "medium" && r.confidence !== "high") return "unclear";
  const pct = num(r.body_fat_pct);
  if (pct === null || pct < PCT_MIN || pct > PCT_MAX) return "unclear";
  // Khoảng rộng hơn 12 điểm cũng là đoán. Trước 23/12 nó bị thu về ±6 rồi hiện như một ước tính bình thường.
  const low = num(r.body_fat_low), high = num(r.body_fat_high);
  if (low !== null && high !== null && Math.abs(high - low) > RANGE_MAX) return "unclear";
  return null;
}

/** Widest honest range, in points. */
export const RANGE_MAX = 12;

/**
 * Lời của model → con số được ghi. Xuất ra để test lái thẳng (như `clampItems` của scan-food).
 * `null` = không ghi (ảnh không đạt `rejection`).
 */
export function clampBody(raw: unknown): {
  body_fat_pct: number; body_fat_low: number; body_fat_high: number; confidence: string; note: string;
} | null {
  if (rejection(raw) !== null) return null;
  const r = raw as Record<string, unknown>;
  const pct = num(r.body_fat_pct)!;
  let low = num(r.body_fat_low) ?? pct - 3;
  let high = num(r.body_fat_high) ?? pct + 3;
  // khoảng luôn bao lấy số giữa, rộng ít nhất 2 điểm (ảnh không đo chính xác hơn thế), nhiều nhất 12
  low = clampPct(Math.min(low, pct - 1));
  high = clampPct(Math.max(high, pct + 1));
  if (high - low > RANGE_MAX) {
    low = clampPct(pct - RANGE_MAX / 2);
    high = clampPct(pct + RANGE_MAX / 2);
  }
  const note = typeof r.note === "string" ? r.note.trim().slice(0, NOTE_MAX) : "";
  return { body_fat_pct: round1(pct), body_fat_low: round1(low), body_fat_high: round1(high), confidence: r.confidence as string, note };
}
