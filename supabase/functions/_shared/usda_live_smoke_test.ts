import { assert } from "jsr:@std/assert@1";
import { UsdaClient, usdaApiKey } from "./usda.ts";

/**
 * Live USDA smoke test (R3) — separate from deterministic CI.
 * Runs only when ASCND_USDA_API_KEY is set in the environment:
 *   ASCND_USDA_API_KEY=... deno test --allow-net --allow-env \
 *     supabase/functions/_shared/usda_live_smoke_test.ts
 * Without the key it skips explicitly. The key is never logged.
 */
const key = usdaApiKey();
Deno.test({
  name: "usda live smoke: search succeeds with configured key",
  ignore: !key,
  fn: async () => {
    const client = new UsdaClient(key!);
    const foods = await client.search("grilled chicken breast");
    assert(foods.length > 0, "live USDA search returned no foods");
  },
});
