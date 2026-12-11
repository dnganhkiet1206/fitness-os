/**
 * Where an item sits in the photo, as fractions of the image (top-left origin), or `null` when the
 * model gave nothing usable. Added 11/12/2026 so the app can pin a number on each dish; optional,
 * and an older app ignores it. A box is rebuilt from four finite numbers, clipped into the image,
 * and dropped when it is degenerate — never guessed.
 */
export function cleanBox(raw: unknown): { x: number; y: number; w: number; h: number } | null {
  if (!raw || typeof raw !== "object") return null;
  const b = raw as Record<string, unknown>;
  const n = [b.x, b.y, b.w, b.h];
  if (!n.every((v) => typeof v === "number" && Number.isFinite(v))) return null;
  const [x0, y0, w0, h0] = n as number[];
  const x = Math.min(Math.max(x0, 0), 1);
  const y = Math.min(Math.max(y0, 0), 1);
  const w = Math.min(Math.max(w0, 0), 1 - x);
  const h = Math.min(Math.max(h0, 0), 1 - y);
  if (w < 0.02 || h < 0.02) return null;
  const r = (v: number) => Math.round(v * 1000) / 1000;
  return { x: r(x), y: r(y), w: r(w), h: r(h) };
}

/** On-device detector labels the app may send (Apple Vision taxonomy words), at most eight. */
const MAX_HINTS = 8;
export function cleanHints(raw: unknown): string[] {
  if (!Array.isArray(raw)) return [];
  const out: string[] = [];
  for (const h of raw) {
    if (typeof h !== "string") continue;
    const w = h.trim().toLowerCase();
    if (!/^[a-z][a-z_]{1,23}$/.test(w) || out.includes(w)) continue;
    out.push(w);
    if (out.length >= MAX_HINTS) break;
  }
  return out;
}
