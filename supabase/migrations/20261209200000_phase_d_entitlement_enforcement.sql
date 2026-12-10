-- Phase 0-D: server-side entitlement enforcement for the documented plan gates.
--
-- The server tier (`current_tier()`, written only by verified store events) is
-- the authority. The client lock in `PlanAccess` is a mirror for UX; calling
-- an Edge Function directly, or this RPC, cannot grant a paid feature:
--   * free: `scan-food` + `body-check` share 3 calls per UTC week
--     (TierPlan.freeWeeklyAI), `ai-weekly-review` is a paid feature;
--   * plus: `scan-food` 20/day; max: `scan-food` 40/day
--     (TierPlan.dailyAI, as advertised on the paywall scan row);
--   * `body-check` keeps its existing 20/day abuse ceiling on paid tiers
--     (the paywall advertises inclusion, no number);
--   * every other kind keeps its existing daily ceiling and the prepaid
--     token-credit overage path. Credits never bypass a tier gate: a wallet
--     is not a subscription.
--
-- Deploy coupling: apply this only together with the billing deploy and
-- configured store products. Before that, free accounts would be limited
-- with no way to buy. Source-only until Kiệt approves deploy.

CREATE OR REPLACE FUNCTION public.ai_gate(p_kind TEXT)
RETURNS TEXT
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = public
AS $$
DECLARE
  v_uid UUID := auth.uid();
  v_tier TEXT;
  v_limit INTEGER;
  v_calls INTEGER;
  v_credit BIGINT;
  v_today DATE := (now() AT TIME ZONE 'utc')::date;
  v_week_start DATE := date_trunc('week', (now() AT TIME ZONE 'utc'))::date;
  v_used INTEGER;
BEGIN
  IF v_uid IS NULL THEN RETURN 'denied'; END IF;
  IF p_kind IS NULL OR p_kind !~ '^[a-z0-9-]{1,40}$' THEN RETURN 'denied'; END IF;

  -- Serialize one account's gate decisions: the free allowance spans two
  -- kinds and seven day rows, so row locks alone cannot stop two concurrent
  -- calls (scan + body) from both reading "2 used" and both passing.
  PERFORM pg_advisory_xact_lock(hashtextextended(v_uid::text, 0));

  -- Fail closed: anything that is not a known paid tier is free. A Sandbox
  -- entitlement row never satisfies current_tier() (store = 'apple' only),
  -- and an expired row reads free.
  v_tier := public.current_tier();
  IF v_tier NOT IN ('plus', 'max') THEN v_tier := 'free'; END IF;

  -- Tier gates first, before counting: a denied call must not burn quota.
  IF p_kind IN ('scan-food', 'body-check') AND v_tier = 'free' THEN
    SELECT COALESCE(SUM(calls), 0) INTO v_used
      FROM public.ai_usage
     WHERE user_id = v_uid
       AND kind IN ('scan-food', 'body-check')
       AND day >= v_week_start AND day < v_week_start + 7;
    IF v_used >= 3 THEN RETURN 'denied'; END IF;
    v_limit := NULL; -- weekly allowance above is the only free ceiling
  ELSIF p_kind = 'ai-weekly-review' AND v_tier = 'free' THEN
    RETURN 'denied';
  ELSE
    v_limit := CASE
      WHEN p_kind = 'scan-food' AND v_tier = 'plus' THEN 20
      WHEN p_kind = 'scan-food' AND v_tier = 'max' THEN 40
      WHEN p_kind = 'ai-coach' THEN 60
      WHEN p_kind = 'scan-food' THEN 40
      WHEN p_kind = 'ai-meal-suggest' THEN 30
      WHEN p_kind = 'ai-smart-nudges' THEN 30
      WHEN p_kind = 'ai-weekly-review' THEN 10
      WHEN p_kind = 'ai-coach-memory' THEN 20
      ELSE 20
    END;
  END IF;

  INSERT INTO public.ai_usage (user_id, day, kind, calls)
  VALUES (v_uid, v_today, p_kind, 1)
  ON CONFLICT (user_id, day, kind)
  DO UPDATE SET calls = public.ai_usage.calls + 1
  RETURNING calls INTO v_calls;

  IF v_limit IS NULL OR v_calls <= v_limit THEN
    RETURN 'ok';
  END IF;

  -- Tier-gated kinds stop here: prepaid credits do not buy past the plan.
  IF p_kind IN ('scan-food', 'body-check', 'ai-weekly-review') THEN
    RETURN 'denied';
  END IF;

  SELECT tokens_remaining INTO v_credit FROM public.ai_credits WHERE user_id = v_uid;
  IF COALESCE(v_credit, 0) > 0 THEN
    RETURN 'overage';
  END IF;

  RETURN 'denied';
END;
$$;

REVOKE ALL ON FUNCTION public.ai_gate(TEXT) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.ai_gate(TEXT) TO authenticated;
