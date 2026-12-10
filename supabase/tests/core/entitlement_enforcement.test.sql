-- Phase 0-D entitlement enforcement: ai_gate reads the server tier only.
-- Free scan/body share 3/week, weekly review is paid, Plus scan 20/day,
-- Max scan 40/day, credits never bypass a tier gate, denied calls do not
-- burn quota, and a client cannot write its own entitlement.
\set ON_ERROR_STOP 1
BEGIN;
INSERT INTO auth.users (id) VALUES
  ('d0000000-0000-4000-8000-000000000001'),
  ('d0000000-0000-4000-8000-000000000002'),
  ('d0000000-0000-4000-8000-000000000003'),
  ('d0000000-0000-4000-8000-000000000004')
ON CONFLICT DO NOTHING;

CREATE OR REPLACE FUNCTION pg_temp.who(u text) RETURNS void LANGUAGE sql AS
  $$ SELECT set_config('request.jwt.claim.sub', u, false),
            set_config('request.jwt.claim.role', 'authenticated', false) $$;
GRANT EXECUTE ON ALL FUNCTIONS IN SCHEMA pg_temp TO authenticated;

-- Plus / Max / expired-Plus entitlements, written as service_role only.
SET ROLE service_role;
INSERT INTO public.entitlements (user_id, tier, store, expires_at) VALUES
  ('d0000000-0000-4000-8000-000000000002', 'plus', 'apple', now() + interval '30 days'),
  ('d0000000-0000-4000-8000-000000000003', 'max', 'apple', now() + interval '30 days'),
  ('d0000000-0000-4000-8000-000000000004', 'plus', 'apple', now() - interval '1 day')
ON CONFLICT (user_id) DO UPDATE SET tier = EXCLUDED.tier, store = EXCLUDED.store,
  expires_at = EXCLUDED.expires_at;
-- Credits must not buy past a tier gate.
INSERT INTO public.ai_credits (user_id, tokens_remaining) VALUES
  ('d0000000-0000-4000-8000-000000000001', 1000000),
  ('d0000000-0000-4000-8000-000000000002', 1000000)
ON CONFLICT (user_id) DO UPDATE SET tokens_remaining = EXCLUDED.tokens_remaining;
RESET ROLE;

-- Free: 2 scan + 1 body pass, the 4th gated call is denied (credits or not),
-- weekly review is denied, and denials do not burn quota.
SELECT pg_temp.who('d0000000-0000-4000-8000-000000000001'); SET ROLE authenticated;
DO $$ BEGIN
  ASSERT public.ai_gate('scan-food') = 'ok', 'D free scan 1';
  ASSERT public.ai_gate('scan-food') = 'ok', 'D free scan 2';
  ASSERT public.ai_gate('body-check') = 'ok', 'D free body shares allowance';
  ASSERT public.ai_gate('scan-food') = 'denied', 'D free 4th gated call denied despite credits';
  ASSERT public.ai_gate('body-check') = 'denied', 'D free body denied after allowance';
  ASSERT public.ai_gate('ai-weekly-review') = 'denied', 'D free weekly review is paid';
  ASSERT public.current_tier() = 'free', 'D free tier';
  -- Non-gated kinds keep their existing ceiling/overage behaviour.
  ASSERT public.ai_gate('ai-coach') = 'ok', 'D free coach unaffected';
END $$;
RESET ROLE;
DO $$ BEGIN
  ASSERT (SELECT COALESCE(SUM(calls), 0) FROM public.ai_usage
           WHERE user_id = 'd0000000-0000-4000-8000-000000000001'
             AND kind IN ('scan-food', 'body-check')) = 3,
    'D denied gated calls burned quota';
  ASSERT NOT EXISTS (SELECT 1 FROM public.ai_usage
           WHERE user_id = 'd0000000-0000-4000-8000-000000000001'
             AND kind = 'ai-weekly-review'),
    'D denied weekly review was counted';
END $$;

-- Plus: scan passes to 20/day, 21st denied despite credits; weekly review ok.
SELECT pg_temp.who('d0000000-0000-4000-8000-000000000002'); SET ROLE authenticated;
DO $$ DECLARE i int; BEGIN
  FOR i IN 1..20 LOOP
    ASSERT public.ai_gate('scan-food') = 'ok', 'D plus scan ' || i;
  END LOOP;
  ASSERT public.ai_gate('scan-food') = 'denied', 'D plus scan 21 denied despite credits';
  ASSERT public.ai_gate('ai-weekly-review') = 'ok', 'D plus weekly review';
  ASSERT public.ai_gate('body-check') = 'ok', 'D plus body check';
END $$;
RESET ROLE;

-- Max: scan passes past the Plus ceiling.
SELECT pg_temp.who('d0000000-0000-4000-8000-000000000003'); SET ROLE authenticated;
DO $$ DECLARE i int; BEGIN
  FOR i IN 1..21 LOOP
    ASSERT public.ai_gate('scan-food') = 'ok', 'D max scan ' || i;
  END LOOP;
END $$;
RESET ROLE;

-- Expired entitlement reads free and is gated as free.
SELECT pg_temp.who('d0000000-0000-4000-8000-000000000004'); SET ROLE authenticated;
DO $$ BEGIN
  ASSERT public.current_tier() = 'free', 'D expired tier reads free';
  ASSERT public.ai_gate('ai-weekly-review') = 'denied', 'D expired weekly review denied';
END $$;
RESET ROLE;

-- No client self-grant: authenticated cannot write entitlements.
SELECT pg_temp.who('d0000000-0000-4000-8000-000000000001'); SET ROLE authenticated;
DO $$ BEGIN
  BEGIN
    INSERT INTO public.entitlements (user_id, tier, store)
    VALUES ('d0000000-0000-4000-8000-000000000001', 'max', 'apple');
    RAISE EXCEPTION 'C1 entitlements client inserted own entitlement';
  EXCEPTION WHEN insufficient_privilege OR check_violation THEN NULL;
  END;
END $$;
RESET ROLE;

ROLLBACK;
