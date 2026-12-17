-- USDA cache authorization (R3 P1): service_role reads/writes, an
-- authenticated client cannot touch the table directly, expired rows
-- are distinguishable, and the usda rate-limit buckets claim correctly.
\set ON_ERROR_STOP 1
BEGIN;
CREATE OR REPLACE FUNCTION pg_temp.who(u text) RETURNS void LANGUAGE sql AS $$ SELECT set_config('request.jwt.claim.sub', u, false), set_config('request.jwt.claim.role', 'authenticated', false) $$;
GRANT EXECUTE ON ALL FUNCTIONS IN SCHEMA pg_temp TO authenticated, anon;
INSERT INTO auth.users (id) VALUES ('0c0c0c0c-0000-4000-8000-00000000000c');

-- service_role write + read + expiry shape
SET ROLE service_role;
INSERT INTO public.usda_food_cache (cache_key, payload, expires_at)
VALUES ('r3testkey0000001', '[{"fdcId":1}]'::jsonb, now() + interval '1 day'),
       ('r3testkey0000002', '{"negative":true}'::jsonb, now() - interval '1 hour');
DO $$ BEGIN
  IF (SELECT count(*) FROM public.usda_food_cache WHERE cache_key LIKE 'r3testkey%') <> 2 THEN
    RAISE EXCEPTION 'service_role cache read/write failed';
  END IF;
  IF NOT EXISTS (SELECT 1 FROM public.usda_food_cache
                 WHERE cache_key = 'r3testkey0000002' AND expires_at <= now()) THEN
    RAISE EXCEPTION 'expired cache row not detectable';
  END IF;
END $$;

-- rate-limit buckets: usda per-user + global allowed, unknown refused
DO $$ BEGIN
  IF NOT public.claim_edge_rate_limit('usda:0c0c0c0c-0000-4000-8000-00000000000c') THEN
    RAISE EXCEPTION 'usda per-user bucket refused first claim';
  END IF;
  IF NOT public.claim_edge_rate_limit('usda:global') THEN
    RAISE EXCEPTION 'usda global bucket refused first claim';
  END IF;
  IF public.claim_edge_rate_limit('usda:not-a-uuid') THEN
    RAISE EXCEPTION 'unknown bucket shape must fail closed';
  END IF;
END $$;
RESET ROLE;

-- authenticated client: no direct access at all
SELECT pg_temp.who('0c0c0c0c-0000-4000-8000-00000000000c'); SET ROLE authenticated;
DO $$ BEGIN
  BEGIN
    PERFORM count(*) FROM public.usda_food_cache;
    RAISE EXCEPTION 'authenticated could read usda_food_cache';
  EXCEPTION WHEN insufficient_privilege THEN NULL;
  END;
  BEGIN
    INSERT INTO public.usda_food_cache (cache_key, payload, expires_at)
    VALUES ('r3testkey0000003', '[]'::jsonb, now() + interval '1 day');
    RAISE EXCEPTION 'authenticated could write usda_food_cache';
  EXCEPTION WHEN insufficient_privilege THEN NULL;
  END;
END $$;
RESET ROLE;
ROLLBACK;
