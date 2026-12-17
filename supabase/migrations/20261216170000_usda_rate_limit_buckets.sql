-- USDA quota buckets in the existing edge rate limiter (R3, 16/12/2026).
-- SOURCE ONLY in this PR. Deploy order: this migration BEFORE deploying
-- food-lookup/scan-food R3, otherwise claimRateLimit("usda:*") returns
-- unavailable and USDA enrichment fails soft (AI estimate kept).
-- USDA allows ~1,000 requests/hour/IP; global budget 600/hour leaves
-- headroom, per-user 60/hour stops one account burning the shared key.

CREATE OR REPLACE FUNCTION public.claim_edge_rate_limit(p_bucket TEXT)
RETURNS BOOLEAN
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = public
AS $$
DECLARE
  v_limit INTEGER;
  v_window TIMESTAMPTZ;
  v_attempts INTEGER;
BEGIN
  IF p_bucket = 'webhook:global' THEN
    v_limit := 120;
    v_window := date_trunc('minute', now());
  ELSIF p_bucket = 'usda:global' THEN
    v_limit := 600;
    v_window := date_trunc('hour', now());
  ELSIF p_bucket ~ '^verify:[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}$' THEN
    v_limit := 30;
    v_window := date_trunc('hour', now());
  ELSIF p_bucket ~ '^usda:[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}$' THEN
    v_limit := 60;
    v_window := date_trunc('hour', now());
  ELSE
    RETURN false;
  END IF;

  DELETE FROM public.edge_rate_limit_buckets
   WHERE bucket = p_bucket AND window_start < v_window - interval '2 hours';

  INSERT INTO public.edge_rate_limit_buckets (bucket, window_start, attempts)
  VALUES (p_bucket, v_window, 1)
  ON CONFLICT (bucket, window_start)
  DO UPDATE SET attempts = public.edge_rate_limit_buckets.attempts + 1,
                updated_at = now()
  RETURNING attempts INTO v_attempts;

  RETURN v_attempts <= v_limit;
END;
$$;

REVOKE ALL ON FUNCTION public.claim_edge_rate_limit(TEXT) FROM PUBLIC, anon, authenticated;
GRANT EXECUTE ON FUNCTION public.claim_edge_rate_limit(TEXT) TO service_role;
