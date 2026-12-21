import { serve } from "https://deno.land/std@0.168.0/http/server.ts";
import { claimRateLimit, corsHeaders, json, postOnly, readJsonBody, requireUser, serviceClient } from "../_shared/guard.ts";
import { bestMatch, enrichedValid, scaleNutrients, supabaseUsdaCache, usdaClient } from "../_shared/usda.ts";
import { servingAmount } from "./serving.ts";

/**
 * USDA FoodData Central lookup for the barcode scanner fallback and generic
 * food reference (R2). Auth required; the USDA key stays in backend secrets.
 * Without `ASCND_USDA_API_KEY` this returns `{ found: false, reason:
 * "not_configured" }` and the app keeps its existing Open Food Facts result.
 *
 * Tra USDA phía server; thiếu khoá thì báo chưa cấu hình, app giữ kết quả cũ.
 */
serve(async (req) => {
  if (req.method === "OPTIONS") return new Response(null, { headers: corsHeaders });
  const method = postOnly(req);
  if (method) return method;
  try {
    const caller = await requireUser(req);
    if (caller instanceof Response) return caller;
    const body = await readJsonBody(req, 16 * 1024);
    if (body instanceof Response) return body;
    // Cache table is service-role-only (R3 P1): the caller's JWT client
    // can never read/write it. Service client stays server-side.
    const client = usdaClient({ cache: supabaseUsdaCache(serviceClient()) });
    if (!client) return json({ found: false, reason: "not_configured" });
    // USDA quota protection reusing the shared edge rate-limit buckets:
    // per-user + global server budget. Limited/unavailable fails soft.
    const perUser = await claimRateLimit(`usda:${caller.userId}`);
    const global = perUser === "allowed" ? await claimRateLimit("usda:global") : perUser;
    if (global !== "allowed") return json({ found: false, reason: "rate_limited" }, 429);

    const barcode = typeof body?.barcode === "string" ? body.barcode.replace(/\D/g, "") : "";
    if (barcode) {
      const food = await client.byBarcode(barcode);
      if (!food || (food.per100 ?? food.per100g).kcal === null) return json({ found: false, reason: "not_found" });
      // No declared serving is not a 100 g serving: fall back to the
      // per-100 basis itself, flagged, so the client says so plainly.
      const serving = servingAmount({
        servingSize: food.servingSize, servingUnit: food.servingUnit, basis: food.basis ?? "per_100g",
      });
      if (!serving) return json({ found: false, reason: "not_found" });
      const n = scaleNutrients(food.per100 ?? food.per100g, serving.amount, serving.basis, serving.unit);
      if (!n || !enrichedValid(n, serving.amount)) return json({ found: false, reason: "not_found" });
      return json({
        found: true,
        source: "usda",
        match_kind: "branded",
        match_confidence: 1,
        fdc_id: food.fdcId,
        food_name: food.description,
        brand: food.brand,
        serving_g: serving.amount,
        serving_known: serving.servingKnown,
        basis: serving.basis,
        serving_unit: serving.servingKnown ? food.servingUnit : serving.unit,
        kcal: n.kcal, protein_g: n.protein_g, carbs_g: n.carbs_g,
        fat_g: n.fat_g, fiber_g: n.fiber_g, sugar_g: n.sugar_g, sodium_mg: n.sodium_mg,
      });
    }

    const query = typeof body?.query === "string" ? body.query.trim().slice(0, 120) : "";
    if (!query) return json({ error: "barcode or query required" }, 400);
    const brand = typeof body?.brand === "string" ? body.brand.trim().slice(0, 80) || null : null;
    // A caller-supplied amount is scaled to as asked; no amount means the
    // per-100 basis, flagged — not an invented 100 g serving.
    const asked = typeof body?.serving_g === "number" && body.serving_g > 0 && body.serving_g <= 5000
      ? body.serving_g : null;
    const servingG = asked ?? 100;
    const foods = await client.search(query);
    const match = bestMatch(query, brand, foods);
    if (!match) return json({ found: false, reason: "no_reliable_match" });
    const basis = match.food.basis ?? "per_100g";
    const n = scaleNutrients(match.food.per100 ?? match.food.per100g, servingG, basis, "g");
    if (!n || !enrichedValid(n, servingG)) return json({ found: false, reason: "no_reliable_match" });
    return json({
      found: true,
      source: "usda",
      match_kind: match.kind,
      match_confidence: match.confidence,
      fdc_id: match.food.fdcId,
      food_name: match.food.description,
      brand: match.food.brand,
      serving_g: servingG,
      serving_known: asked !== null,
      basis,
      kcal: n.kcal, protein_g: n.protein_g, carbs_g: n.carbs_g,
      fat_g: n.fat_g, fiber_g: n.fiber_g, sugar_g: n.sugar_g, sodium_mg: n.sodium_mg,
    });
  } catch {
    return json({ found: false, reason: "lookup_failed" });
  }
});
