-- USDA FoodData Central response cache (Nutrition Scanner R2, 16/12/2026).
-- SOURCE ONLY in this PR: not applied to production. Deploy order when
-- approved: this migration, secret ASCND_USDA_API_KEY, then scan-food +
-- food-lookup. The functions fail soft without the table or the key.
--
-- Cache tra cứu USDA; chỉ service_role đọc/ghi, client không có đường nào.

CREATE TABLE IF NOT EXISTS public.usda_food_cache (
  cache_key  text PRIMARY KEY CHECK (char_length(cache_key) BETWEEN 16 AND 128),
  payload    jsonb NOT NULL,
  expires_at timestamptz NOT NULL,
  created_at timestamptz NOT NULL DEFAULT now(),
  updated_at timestamptz NOT NULL DEFAULT now()
);

ALTER TABLE public.usda_food_cache ENABLE ROW LEVEL SECURITY;
ALTER TABLE public.usda_food_cache FORCE ROW LEVEL SECURITY;
REVOKE ALL ON public.usda_food_cache FROM PUBLIC, anon, authenticated;
GRANT SELECT, INSERT, UPDATE, DELETE ON public.usda_food_cache TO service_role;

CREATE INDEX IF NOT EXISTS usda_food_cache_expires_idx
  ON public.usda_food_cache (expires_at);
