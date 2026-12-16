import { serve } from "https://deno.land/std@0.168.0/http/server.ts";
import { corsHeaders, json, postOnly, readJsonBody, requireUser } from "../_shared/guard.ts";
import { bestMatch, scaleNutrients, supabaseUsdaCache, usdaClient } from "../_shared/usda.ts";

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
    const client = usdaClient({ cache: supabaseUsdaCache(caller.supabase) });
    if (!client) return json({ found: false, reason: "not_configured" });

    const barcode = typeof body?.barcode === "string" ? body.barcode.replace(/\D/g, "") : "";
    if (barcode) {
      const food = await client.byBarcode(barcode);
      if (!food || food.per100g.kcal === null) return json({ found: false, reason: "not_found" });
      const servingG = food.servingSize && food.servingSize > 0 ? food.servingSize : 100;
      const n = scaleNutrients(food.per100g, servingG);
      return json({
        found: true,
        source: "usda",
        match_kind: "branded",
        match_confidence: 1,
        fdc_id: food.fdcId,
        food_name: food.description,
        brand: food.brand,
        serving_g: servingG,
        serving_unit: food.servingUnit,
        kcal: n.kcal, protein_g: n.protein_g, carbs_g: n.carbs_g,
        fat_g: n.fat_g, fiber_g: n.fiber_g, sugar_g: n.sugar_g, sodium_mg: n.sodium_mg,
      });
    }

    const query = typeof body?.query === "string" ? body.query.trim().slice(0, 120) : "";
    if (!query) return json({ error: "barcode or query required" }, 400);
    const brand = typeof body?.brand === "string" ? body.brand.trim().slice(0, 80) || null : null;
    const servingG = typeof body?.serving_g === "number" && body.serving_g > 0 && body.serving_g <= 5000
      ? body.serving_g : 100;
    const foods = await client.search(query);
    const match = bestMatch(query, brand, foods);
    if (!match) return json({ found: false, reason: "no_reliable_match" });
    const n = scaleNutrients(match.food.per100g, servingG);
    return json({
      found: true,
      source: "usda",
      match_kind: match.kind,
      match_confidence: match.confidence,
      fdc_id: match.food.fdcId,
      food_name: match.food.description,
      brand: match.food.brand,
      serving_g: servingG,
      kcal: n.kcal, protein_g: n.protein_g, carbs_g: n.carbs_g,
      fat_g: n.fat_g, fiber_g: n.fiber_g, sugar_g: n.sugar_g, sodium_mg: n.sodium_mg,
    });
  } catch {
    return json({ found: false, reason: "lookup_failed" });
  }
});
