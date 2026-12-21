/**
 * USDA FoodData Central client + matching (Nutrition Scanner R2, 16/12/2026).
 *
 * Backend-only: the API key lives in the `ASCND_USDA_API_KEY` Supabase
 * secret and never reaches the iOS app, logs, or responses. Without the key
 * every entry point returns null and callers keep their existing fallback
 * (AI estimate / Open Food Facts) — USDA is a reference source, never a
 * dependency a scan waits on.
 *
 * Khoá chỉ ở backend; thiếu khoá thì tắt êm, giữ fallback cũ.
 */

export interface UsdaNutrients {
  kcal: number | null;
  protein_g: number | null;
  carbs_g: number | null;
  fat_g: number | null;
  fiber_g: number | null;
  sugar_g: number | null;
  sodium_mg: number | null;
}

export interface UsdaFood {
  fdcId: number;
  description: string;
  dataType: string;
  brand: string | null;
  gtinUpc: string | null;
  /** Serving the branded label declares, when present. */
  servingSize: number | null;
  servingUnit: string | null;
  /** Measurement basis of `per100`: FDC liquids may be per 100 ml. */
  basis: "per_100g" | "per_100ml";
  /** Nutrients normalized to per-100 of `basis`; missing stays null. */
  per100: UsdaNutrients;
  /** @deprecated alias kept for cached payloads; use per100 + basis. */
  per100g: UsdaNutrients;
}

export interface UsdaMatch {
  food: UsdaFood;
  confidence: number;
  /** "branded" for an exact branded record, "generic" for a reference food. */
  kind: "branded" | "generic";
}

const BASE = "https://api.nal.usda.gov/fdc/v1";
export const USDA_DATA_TYPES = ["Foundation", "SR Legacy", "Survey (FNDDS)", "Branded"];

export function usdaApiKey(env: (k: string) => string | undefined = (k) => Deno.env.get(k)): string | null {
  try {
    const key = env("ASCND_USDA_API_KEY")?.trim();
    return key ? key : null;
  } catch {
    return null; // env not permitted (CI) reads as not configured
  }
}

/* ── normalization ─────────────────────────────────────────────────────── */

const NUTRIENT_IDS: Record<keyof UsdaNutrients, number[]> = {
  kcal: [208],
  protein_g: [203],
  carbs_g: [205],
  fat_g: [204],
  fiber_g: [291],
  sugar_g: [269, 2000],
  sodium_mg: [307],
};

function num(v: unknown): number | null {
  const n = typeof v === "number" ? v : typeof v === "string" && v.trim() !== "" ? Number(v) : NaN;
  return Number.isFinite(n) && n >= 0 ? n : null;
}

/**
 * One FDC record (search hit or /food detail) → normalized per-100g food.
 *
 * Search hits carry `foodNutrients` per 100g for generic types and per
 * serving for Branded when `servingSize` is present in some payloads; the
 * detail endpoint is per 100g with `labelNutrients` per serving. We read the
 * per-100g array only and keep the declared serving separately, so the two
 * bases are never mixed. kcal falls back to kJ (268) / 4.184.
 */
export function normalizeUsdaFood(raw: unknown): UsdaFood | null {
  if (!raw || typeof raw !== "object") return null;
  const r = raw as Record<string, unknown>;
  const fdcId = num(r.fdcId);
  const description = typeof r.description === "string" ? r.description.trim() : "";
  if (fdcId === null || !description) return null;
  const byId = new Map<number, number>();
  const nutrients = Array.isArray(r.foodNutrients) ? r.foodNutrients : [];
  for (const entry of nutrients) {
    if (!entry || typeof entry !== "object") continue;
    const e = entry as Record<string, unknown>;
    const id = num(e.nutrientId ?? (e.nutrient as Record<string, unknown> | undefined)?.id);
    const value = num(e.value ?? e.amount);
    if (id !== null && value !== null && !byId.has(id)) byId.set(id, value);
  }
  const per100 = {} as UsdaNutrients;
  for (const key of Object.keys(NUTRIENT_IDS) as (keyof UsdaNutrients)[]) {
    per100[key] = NUTRIENT_IDS[key].map((id) => byId.get(id)).find((v) => v !== undefined) ?? null;
  }
  if (per100.kcal === null && byId.has(268)) per100.kcal = Math.round((byId.get(268)! / 4.184) * 10) / 10;
  const unitRaw = typeof r.servingSizeUnit === "string" ? r.servingSizeUnit.trim().toLowerCase() : "";
  const basis = (unitRaw === "ml" || unitRaw === "milliliter" || unitRaw === "milliliters")
    ? "per_100ml" as const : "per_100g" as const;
  const brand = typeof r.brandOwner === "string" && r.brandOwner.trim()
    ? r.brandOwner.trim()
    : typeof r.brandName === "string" && r.brandName.trim() ? r.brandName.trim() : null;
  return {
    fdcId,
    description,
    dataType: typeof r.dataType === "string" ? r.dataType : "",
    brand,
    gtinUpc: typeof r.gtinUpc === "string" && r.gtinUpc.trim() ? r.gtinUpc.trim() : null,
    servingSize: num(r.servingSize),
    servingUnit: typeof r.servingSizeUnit === "string" && r.servingSizeUnit.trim() ? r.servingSizeUnit.trim() : null,
    basis,
    per100,
    per100g: per100,
  };
}

/**
 * Scale per-100 nutrients to a portion in the SAME unit as the basis.
 * Returns null on a gram/ml mismatch: 1 ml is not 1 g for oil or syrup,
 * and without a known density the caller keeps the AI estimate instead
 * of inventing a conversion. Null nutrients stay null.
 */
export function scaleNutrients(
  per100: UsdaNutrients, amount: number,
  basis: "per_100g" | "per_100ml" = "per_100g", unit: "g" | "ml" = "g",
): UsdaNutrients | null {
  if ((basis === "per_100ml") !== (unit === "ml")) return null;
  if (!Number.isFinite(amount) || amount <= 0) return null;
  const f = amount / 100;
  const out = {} as UsdaNutrients;
  for (const key of Object.keys(per100) as (keyof UsdaNutrients)[]) {
    const v = per100[key];
    out[key] = v === null ? null : Math.round(v * f * 10) / 10;
  }
  return out;
}

/* ── matching ──────────────────────────────────────────────────────────── */

const STOP = new Set(["the", "a", "an", "of", "with", "and", "in", "on", "per"]);

/**
 * Preparation groups (NUT-03). A stated preparation is a hard gate, but the
 * gate is the group, not the exact word: FDC describes the same dry-heat
 * chicken breast as "cooked, roasted" where the photo shows it grilled, and
 * an exact-word gate made enrichment nearly dead for exactly the common
 * foods it exists for. Groups are nutritionally near-equivalent methods;
 * across groups (fried vs grilled, anything vs raw) the gate still refuses,
 * because added fat and raw-vs-cooked change the numbers materially.
 * "canned"/"frozen" are state gates of their own: canned tuna in oil is not
 * fresh tuna, and a query that states the state must not match without it.
 */
const PREP_GROUPS: Record<string, string[]> = {
  raw: ["raw"],
  dry: ["grilled", "roasted", "baked", "broiled"],
  wet: ["boiled", "poached", "steamed", "simmered", "stewed", "braised"],
  fat: ["fried", "sauteed"],
  cured: ["smoked", "cured", "pickled", "fermented"],
  dried: ["dried"],
  canned: ["canned"],
  frozen: ["frozen"],
};
const PREP_GROUP_OF = new Map<string, string>(
  Object.entries(PREP_GROUPS).flatMap(([g, words]) => words.map((w) => [w, g] as const)),
);
/** Foods where an unstated preparation must not silently resolve to raw. */
const RAW_RISK = new Set([
  "chicken", "beef", "pork", "turkey", "lamb", "fish", "salmon", "tuna",
  "shrimp", "egg", "eggs", "steak", "meat",
]);

export function normalizeName(s: string): string[] {
  return s.toLowerCase().normalize("NFD").replace(/[\u0300-\u036f]/g, "")
    .replace(/[^a-z0-9 ]/g, " ").split(/\s+/).filter((t) => t && !STOP.has(t));
}

function prepOf(tokens: string[]): Set<string> {
  return new Set(tokens.filter((t) => PREP_GROUP_OF.has(t) || t === "cooked"));
}

/**
 * Attribute contradictions (NUT-03): FDC often omits "skinless"/"boneless"
 * ("meat only" is its spelling), so presence is not gated — but a candidate
 * that states the opposite of what the query states is a different food
 * (skin-on, sweetened, salted) and is refused outright.
 */
function contradicts(q: Set<string>, c: Set<string>): boolean {
  if (q.has("skinless") && c.has("skin") && !c.has("skinless")) return true;
  if (q.has("boneless") && c.has("bone") && !c.has("boneless")) return true;
  if (q.has("unsweetened") && c.has("sweetened")) return true;
  if (q.has("sweetened") && c.has("unsweetened")) return true;
  const cUnsalted = c.has("unsalted") || (c.has("without") && c.has("salt"));
  if (q.has("unsalted") && c.has("salted") && !cUnsalted) return true;
  if (q.has("salted") && cUnsalted) return true;
  return false;
}

/**
 * Score one candidate against the identified food. Preparation state is a
 * hard gate when the query states one: grilled chicken breast must not
 * silently become raw or fried chicken breast. Brand agreement boosts
 * branded records; a branded record for a different (or unstated) brand is
 * penalized, and a generic record standing in for a stated brand slightly
 * so — the package in the photo is evidence a generic record ignores.
 */
export function matchScore(query: string, brand: string | null, food: UsdaFood): number {
  const q = normalizeName(query);
  const c = normalizeName(food.description);
  if (!q.length || !c.length) return 0;
  const qSet = new Set(q);
  const cSet = new Set(c);
  if (contradicts(qSet, cSet)) return 0;
  const qPrep = prepOf(q);
  const cPrep = prepOf(c);
  const cGroups = new Set([...cPrep].map((p) => PREP_GROUP_OF.get(p)).filter(Boolean));
  for (const p of qPrep) {
    if (p === "cooked") {
      // Generic "cooked" is satisfied by any cooked preparation, never raw.
      if (cPrep.size === 0 || (cPrep.size === 1 && cPrep.has("raw"))) return 0;
    } else if (!cGroups.has(PREP_GROUP_OF.get(p)!)) return 0;
  }
  if (qPrep.size > 0 && !qPrep.has("raw") && cPrep.has("raw")) return 0;
  if (qPrep.has("raw") && [...cPrep].some((p) => p !== "raw")) return 0;
  // Preparation and attribute tokens are gate-enforced above, so a stated
  // one that the candidate satisfies by group ("grilled" vs FDC's
  // "roasted") or by silence ("skinless" vs "meat only") counts as a hit;
  // counting only literal tokens dropped exactly those matches under the
  // threshold and re-killed the enrichment this gate exists to allow.
  const ATTRS = new Set(["skinless", "boneless", "sweetened", "unsweetened", "salted", "unsalted"]);
  const hit = [...qSet].filter((t) =>
    cSet.has(t) || qPrep.has(t) || ATTRS.has(t)).length;
  const recall = hit / qSet.size;
  const precision = Math.min(1, hit / cSet.size);
  let score = recall * 0.85 + precision * 0.15;
  if (brand) {
    const bq = new Set(normalizeName(brand));
    if (food.brand) {
      const bc = new Set(normalizeName(food.brand));
      const agreed = bq.size > 0 && [...bq].filter((t) => bc.has(t)).length / bq.size >= 0.5;
      // A wrong-brand record with an identical name must fall under the
      // threshold on its own: same product name, different formulation.
      score += agreed ? 0.15 : -0.25;
    } else if (food.dataType === "Branded") {
      score += -0.25; // branded record, brand unstated: cannot verify it is this package
    } else {
      score += -0.05; // generic record for a stated brand
    }
  }
  if ([...qPrep].some((p) => cPrep.has(p))) score += 0.05;
  // No preparation stated for a food that is not eaten raw as photographed:
  // prefer the cooked record, and let ambiguity refuse if they stay close.
  if (qPrep.size === 0 && cPrep.has("raw") && q.some((t) => RAW_RISK.has(t))) score -= 0.15;
  return Math.max(0, Math.min(1, score));
}

/** Best reliable match, or null. Similarity alone is never an exact match. */
export function bestMatch(
  query: string, brand: string | null, foods: UsdaFood[], threshold = 0.8,
): UsdaMatch | null {
  const scoredAll = foods
    .map((food) => ({ food, confidence: matchScore(query, brand, food) }))
    .filter((s) => (s.food.per100 ?? s.food.per100g).kcal !== null)
    .sort((a, b) => b.confidence - a.confidence);
  // Ambiguity is about different foods scoring alike, not the same food
  // listed twice: FDC carries near-identical Foundation/SR Legacy records
  // under one description, and counting the twin as a rival refused clear
  // matches. Collapse identical description+brand, keep the best-scored.
  const seen = new Set<string>();
  const scored = scoredAll.filter((s) => {
    const key = `${normalizeName(s.food.description).join(" ")}|${normalizeName(s.food.brand ?? "").join(" ")}`;
    if (seen.has(key)) return false;
    seen.add(key);
    return true;
  });
  const top = scored[0];
  if (!top || top.confidence < threshold) return null;
  const second = scored[1];
  if (second && top.confidence - second.confidence < 0.05 && top.confidence < 0.95) return null;
  return {
    food: top.food,
    confidence: Math.round(top.confidence * 100) / 100,
    kind: top.food.dataType === "Branded" ? "branded" : "generic",
  };
}

/* ── client ────────────────────────────────────────────────────────────── */

export interface UsdaCache {
  get(key: string): Promise<unknown | null>;
  set(key: string, value: unknown, ttlDays: number): Promise<void>;
}

export interface UsdaClientDeps {
  fetchFn?: typeof fetch;
  cache?: UsdaCache | null;
  sleep?: (ms: number) => Promise<void>;
  timeoutMs?: number;
}

async function hashKey(s: string): Promise<string> {
  const digest = await crypto.subtle.digest("SHA-256", new TextEncoder().encode(s));
  return [...new Uint8Array(digest)].map((b) => b.toString(16).padStart(2, "0")).join("");
}

export class UsdaClient {
  private inflight = new Map<string, Promise<unknown>>();
  constructor(private key: string, private deps: UsdaClientDeps = {}) {}

  private dedupe<T>(key: string, run: () => Promise<T>): Promise<T> {
    const existing = this.inflight.get(key) as Promise<T> | undefined;
    if (existing) return existing;
    const p = run().finally(() => this.inflight.delete(key));
    this.inflight.set(key, p);
    return p;
  }

  private async request(path: string, init?: RequestInit): Promise<unknown | null> {
    const fetchFn = this.deps.fetchFn ?? fetch;
    const sleep = this.deps.sleep ?? ((ms: number) => new Promise((r) => setTimeout(r, ms)));
    for (let attempt = 0; attempt < 2; attempt++) {
      try {
        // Official FDC contract: `api_key` query parameter (api-guide).
        // Never log this URL — it carries the key.
        const sep = path.includes("?") ? "&" : "?";
        const res = await fetchFn(`${BASE}${path}${sep}api_key=${encodeURIComponent(this.key)}`, {
          ...init,
          headers: { "Content-Type": "application/json", ...(init?.headers ?? {}) },
          signal: AbortSignal.timeout(this.deps.timeoutMs ?? 4000),
        });
        if (res.ok) return await res.json().catch(() => null);
        if ((res.status === 429 || res.status >= 500) && attempt === 0) {
          const retryAfter = Number(res.headers.get("retry-after"));
          await sleep(Math.min(Number.isFinite(retryAfter) && retryAfter > 0 ? retryAfter * 1000 : 500, 2000));
          continue;
        }
        return null;
      } catch {
        if (attempt === 0) { await sleep(300); continue; }
        return null;
      }
    }
    return null;
  }

  async search(query: string, dataTypes: string[] = USDA_DATA_TYPES): Promise<UsdaFood[]> {
    const cacheKey = await hashKey(`search:${query.toLowerCase()}:${dataTypes.join(",")}`);
    return this.dedupe(cacheKey, async () => {
      const cached = await this.deps.cache?.get(cacheKey).catch(() => null);
      if (Array.isArray(cached)) return cached as UsdaFood[];
      if (cached && typeof cached === "object" && (cached as { negative?: boolean }).negative) return [];
      const body = await this.request("/foods/search", {
        method: "POST",
        body: JSON.stringify({ query, dataType: dataTypes, pageSize: 10 }),
      }) as { foods?: unknown[] } | null;
      const foods = (body?.foods ?? []).map(normalizeUsdaFood).filter((f): f is UsdaFood => f !== null);
      // Negative results cached 1 day so a missing food does not burn
      // USDA quota on every scan; positive results keep 30 days.
      if (foods.length) await this.deps.cache?.set(cacheKey, foods, 30).catch(() => {});
      else if (body) await this.deps.cache?.set(cacheKey, { negative: true }, 1).catch(() => {});
      return foods;
    });
  }

  async byBarcode(code: string): Promise<UsdaFood | null> {
    const foods = await this.search(code, ["Branded"]);
    const normalized = code.replace(/^0+/, "");
    return foods.find((f) => f.gtinUpc && f.gtinUpc.replace(/^0+/, "") === normalized) ?? null;
  }

  async detail(fdcId: number): Promise<UsdaFood | null> {
    const cacheKey = await hashKey(`food:${fdcId}`);
    const cached = await this.deps.cache?.get(cacheKey).catch(() => null);
    if (cached && typeof cached === "object") return cached as UsdaFood;
    const body = await this.request(`/food/${fdcId}`);
    const food = normalizeUsdaFood(body);
    if (food) await this.deps.cache?.set(cacheKey, food, 90).catch(() => {});
    return food;
  }
}

/** Client when the secret is configured, else null (fail-soft). */
export function usdaClient(deps: UsdaClientDeps = {}): UsdaClient | null {
  const key = usdaApiKey();
  return key ? new UsdaClient(key, deps) : null;
}

/**
 * Supabase-backed cache over `usda_food_cache` (migration in this PR, not yet
 * applied to production). Any error — table missing included — reads as a
 * cache miss, so deploying the function before the migration is safe.
 */
export function supabaseUsdaCache(supabase: {
  from: (t: string) => any; // deno-lint-ignore no-explicit-any
}): UsdaCache {
  return {
    async get(key) {
      const { data, error } = await supabase.from("usda_food_cache")
        .select("payload,expires_at").eq("cache_key", key).maybeSingle();
      if (error || !data || new Date(data.expires_at) <= new Date()) return null;
      return data.payload;
    },
    async set(key, value, ttlDays) {
      const expires = new Date(Date.now() + ttlDays * 86_400_000).toISOString();
      await supabase.from("usda_food_cache")
        .upsert({ cache_key: key, payload: value, expires_at: expires }, { onConflict: "cache_key" });
    },
  };
}

/**
 * Post-enrichment validation (R3): USDA numbers replacing an AI estimate
 * must still describe a plausible portion. Invalid records are rejected
 * whole — never clamped — and the caller keeps the AI estimate.
 */
export function enrichedValid(n: UsdaNutrients, amount: number): boolean {
  if (n.kcal === null || n.protein_g === null || n.carbs_g === null || n.fat_g === null) return false;
  const vals = [n.kcal, n.protein_g, n.carbs_g, n.fat_g, n.fiber_g ?? 0];
  if (!vals.every((v) => Number.isFinite(v) && v >= 0)) return false;
  if (n.kcal > 10_000 || vals.slice(1).some((v) => v > 2_000)) return false;
  if (amount > 0) {
    if (n.protein_g + n.carbs_g + n.fat_g > amount * 1.15 + 5) return false;
    if (n.kcal > amount * 9.5 + 20) return false;
  }
  const macroKcal = 4 * n.protein_g + 4 * Math.max(n.carbs_g - (n.fiber_g ?? 0), 0)
    + 2 * (n.fiber_g ?? 0) + 9 * n.fat_g;
  if (macroKcal > n.kcal * 1.4 + 40) return false;
  return true;
}
