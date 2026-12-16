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
  /** Nutrients normalized to per-100g; missing stays null, never 0. */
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
  const key = env("ASCND_USDA_API_KEY")?.trim();
  return key ? key : null;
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
  const per100g = {} as UsdaNutrients;
  for (const key of Object.keys(NUTRIENT_IDS) as (keyof UsdaNutrients)[]) {
    per100g[key] = NUTRIENT_IDS[key].map((id) => byId.get(id)).find((v) => v !== undefined) ?? null;
  }
  if (per100g.kcal === null && byId.has(268)) per100g.kcal = Math.round((byId.get(268)! / 4.184) * 10) / 10;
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
    per100g,
  };
}

/** Scale per-100g nutrients to a portion; nulls stay null. */
export function scaleNutrients(per100g: UsdaNutrients, grams: number): UsdaNutrients {
  const f = grams / 100;
  const out = {} as UsdaNutrients;
  for (const key of Object.keys(per100g) as (keyof UsdaNutrients)[]) {
    const v = per100g[key];
    out[key] = v === null ? null : Math.round(v * f * 10) / 10;
  }
  return out;
}

/* ── matching ──────────────────────────────────────────────────────────── */

const STOP = new Set(["the", "a", "an", "of", "with", "and", "in", "on", "per"]);
const PREP = ["raw", "cooked", "fried", "grilled", "boiled", "baked", "roasted", "steamed", "smoked", "dried"];

export function normalizeName(s: string): string[] {
  return s.toLowerCase().normalize("NFD").replace(/[\u0300-\u036f]/g, "")
    .replace(/[^a-z0-9 ]/g, " ").split(/\s+/).filter((t) => t && !STOP.has(t));
}

function prepOf(tokens: string[]): Set<string> {
  return new Set(PREP.filter((p) => tokens.includes(p)));
}

/**
 * Score one candidate against the identified food. Preparation state is a
 * hard gate when the query states one: grilled chicken breast must not
 * silently become raw chicken breast. Brand agreement boosts branded
 * records; a branded record for a different brand is penalized.
 */
export function matchScore(query: string, brand: string | null, food: UsdaFood): number {
  const q = normalizeName(query);
  const c = normalizeName(food.description);
  if (!q.length || !c.length) return 0;
  const qPrep = prepOf(q);
  const cPrep = prepOf(c);
  // A stated preparation must be present in the candidate; "cooked, grilled"
  // satisfies "grilled", raw never satisfies a cooked preparation.
  for (const p of qPrep) if (!cPrep.has(p) && !(p === "cooked" && cPrep.size > 0 && !cPrep.has("raw"))) return 0;
  if (qPrep.size > 0 && !qPrep.has("raw") && cPrep.has("raw")) return 0;
  const qSet = new Set(q);
  const cSet = new Set(c);
  const hit = [...qSet].filter((t) => cSet.has(t)).length;
  const recall = hit / qSet.size;
  const precision = hit / cSet.size;
  let score = recall * 0.85 + precision * 0.15;
  if (brand && food.brand) {
    const bq = new Set(normalizeName(brand));
    const bc = new Set(normalizeName(food.brand));
    score += [...bq].some((t) => bc.has(t)) ? 0.15 : -0.2;
  }
  if ([...qPrep].some((p) => cPrep.has(p))) score += 0.05;
  return Math.max(0, Math.min(1, score));
}

/** Best reliable match, or null. Similarity alone is never an exact match. */
export function bestMatch(
  query: string, brand: string | null, foods: UsdaFood[], threshold = 0.8,
): UsdaMatch | null {
  const scored = foods
    .map((food) => ({ food, confidence: matchScore(query, brand, food) }))
    .filter((s) => s.food.per100g.kcal !== null)
    .sort((a, b) => b.confidence - a.confidence);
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
  constructor(private key: string, private deps: UsdaClientDeps = {}) {}

  private async request(path: string, init?: RequestInit): Promise<unknown | null> {
    const fetchFn = this.deps.fetchFn ?? fetch;
    const sleep = this.deps.sleep ?? ((ms: number) => new Promise((r) => setTimeout(r, ms)));
    for (let attempt = 0; attempt < 2; attempt++) {
      try {
        const res = await fetchFn(`${BASE}${path}`, {
          ...init,
          headers: { "X-Api-Key": this.key, "Content-Type": "application/json", ...(init?.headers ?? {}) },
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
    const cached = await this.deps.cache?.get(cacheKey).catch(() => null);
    if (Array.isArray(cached)) return cached as UsdaFood[];
    const body = await this.request("/foods/search", {
      method: "POST",
      body: JSON.stringify({ query, dataType: dataTypes, pageSize: 10 }),
    }) as { foods?: unknown[] } | null;
    const foods = (body?.foods ?? []).map(normalizeUsdaFood).filter((f): f is UsdaFood => f !== null);
    if (foods.length) await this.deps.cache?.set(cacheKey, foods, 30).catch(() => {});
    return foods;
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
