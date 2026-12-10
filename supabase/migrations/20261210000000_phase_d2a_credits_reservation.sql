-- Phase D.2-A: atomic AI-credit reservations and an auditable ledger.
--
-- Accounting unit: one internal token credit, exactly the unit already stored
-- in ai_credits.tokens_remaining and reported as provider usage.total_tokens.
-- tokens_remaining is AVAILABLE balance. tokens_reserved is balance moved out
-- of available for in-flight overage operations. Legacy balances are preserved
-- unchanged; no historical ledger entries are fabricated.
--
-- Deploy coupling: apply together with the Edge Functions in this change.
-- The old client-callable ai_gate/claim_ai_call/spend_ai_tokens paths are
-- revoked here, so old functions would fail closed after this migration.

ALTER TABLE public.ai_credits
  ADD COLUMN IF NOT EXISTS tokens_reserved BIGINT NOT NULL DEFAULT 0
    CHECK (tokens_reserved >= 0);

COMMENT ON COLUMN public.ai_credits.tokens_remaining IS
  'Available AI token credits (not reserved). Server-written only.';
COMMENT ON COLUMN public.ai_credits.tokens_reserved IS
  'AI token credits held by reserved/uncertain operations. Server-written only.';

CREATE TABLE IF NOT EXISTS public.ai_credit_reservations (
  id UUID PRIMARY KEY DEFAULT gen_random_uuid(),
  user_id UUID NOT NULL REFERENCES auth.users(id) ON DELETE CASCADE,
  idempotency_key TEXT NOT NULL CHECK (char_length(idempotency_key) BETWEEN 16 AND 128),
  kind TEXT NOT NULL CHECK (kind IN (
    'ai-coach', 'ai-coach-memory', 'ai-log-parse', 'ai-meal-suggest',
    'ai-smart-nudges', 'ai-weekly-review', 'body-check', 'scan-food'
  )),
  gate TEXT NOT NULL CHECK (gate IN ('ok', 'overage')),
  reserved_tokens BIGINT NOT NULL CHECK (reserved_tokens >= 0),
  settled_tokens BIGINT CHECK (settled_tokens IS NULL OR settled_tokens >= 0),
  charged_tokens BIGINT CHECK (charged_tokens IS NULL OR charged_tokens >= 0),
  status TEXT NOT NULL DEFAULT 'reserved'
    CHECK (status IN ('reserved', 'settled', 'released', 'uncertain')),
  provider_ref TEXT CHECK (provider_ref IS NULL OR char_length(provider_ref) <= 200),
  error_code TEXT CHECK (error_code IS NULL OR char_length(error_code) <= 100),
  anomaly BOOLEAN NOT NULL DEFAULT false,
  created_at TIMESTAMPTZ NOT NULL DEFAULT now(),
  expires_at TIMESTAMPTZ NOT NULL DEFAULT (now() + interval '15 minutes'),
  settled_at TIMESTAMPTZ,
  released_at TIMESTAMPTZ,
  updated_at TIMESTAMPTZ NOT NULL DEFAULT now(),
  UNIQUE (user_id, idempotency_key),
  CHECK ((gate = 'overage') = (reserved_tokens > 0)),
  CHECK (status <> 'settled' OR (settled_tokens IS NOT NULL AND charged_tokens IS NOT NULL AND settled_at IS NOT NULL)),
  CHECK (status <> 'released' OR released_at IS NOT NULL)
);

CREATE INDEX IF NOT EXISTS ai_credit_reservations_recovery_idx
  ON public.ai_credit_reservations (status, expires_at)
  WHERE status IN ('reserved', 'uncertain');
CREATE INDEX IF NOT EXISTS ai_credit_reservations_user_created_idx
  ON public.ai_credit_reservations (user_id, created_at DESC);

CREATE TABLE IF NOT EXISTS public.ai_credit_ledger (
  id UUID PRIMARY KEY DEFAULT gen_random_uuid(),
  reservation_id UUID NOT NULL REFERENCES public.ai_credit_reservations(id) ON DELETE CASCADE,
  user_id UUID NOT NULL REFERENCES auth.users(id) ON DELETE CASCADE,
  event_type TEXT NOT NULL CHECK (event_type IN ('reserved', 'settled', 'released', 'uncertain')),
  amount_tokens BIGINT NOT NULL CHECK (amount_tokens >= 0),
  error_code TEXT CHECK (error_code IS NULL OR char_length(error_code) <= 100),
  created_at TIMESTAMPTZ NOT NULL DEFAULT now(),
  UNIQUE (reservation_id, event_type)
);

CREATE INDEX IF NOT EXISTS ai_credit_ledger_user_created_idx
  ON public.ai_credit_ledger (user_id, created_at DESC);

ALTER TABLE public.ai_credit_reservations ENABLE ROW LEVEL SECURITY;
ALTER TABLE public.ai_credit_reservations FORCE ROW LEVEL SECURITY;
ALTER TABLE public.ai_credit_ledger ENABLE ROW LEVEL SECURITY;
ALTER TABLE public.ai_credit_ledger FORCE ROW LEVEL SECURITY;

DROP POLICY IF EXISTS "Users can view own ai credit reservations" ON public.ai_credit_reservations;
CREATE POLICY "Users can view own ai credit reservations"
  ON public.ai_credit_reservations FOR SELECT
  USING (auth.uid() = user_id);
DROP POLICY IF EXISTS "Users can view own ai credit ledger" ON public.ai_credit_ledger;
CREATE POLICY "Users can view own ai credit ledger"
  ON public.ai_credit_ledger FOR SELECT
  USING (auth.uid() = user_id);

REVOKE ALL ON TABLE public.ai_credit_reservations FROM PUBLIC, anon, authenticated;
REVOKE ALL ON TABLE public.ai_credit_ledger FROM PUBLIC, anon, authenticated;
GRANT SELECT ON TABLE public.ai_credit_reservations TO authenticated;
GRANT SELECT ON TABLE public.ai_credit_ledger TO authenticated;
GRANT SELECT, INSERT, UPDATE ON TABLE public.ai_credit_reservations TO service_role;
-- Ledger is append-only for the API role: no UPDATE/DELETE grant.
GRANT SELECT, INSERT ON TABLE public.ai_credit_ledger TO service_role;

-- Reserve quota and, for overage, the full server-defined maximum charge in
-- one transaction. Service-role only: Edge first validates the user JWT, then
-- passes that verified user id. Clients cannot reserve, debit, settle, or
-- release accounting records directly.
CREATE OR REPLACE FUNCTION public.reserve_ai_operation(
  p_user_id UUID,
  p_kind TEXT,
  p_idempotency_key TEXT
)
RETURNS TABLE (
  status TEXT,
  reservation_id UUID,
  gate TEXT,
  reserved_tokens BIGINT,
  expires_at TIMESTAMPTZ
)
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = public
AS $$
DECLARE
  v_tier TEXT;
  v_limit INTEGER;
  v_calls INTEGER;
  v_used INTEGER;
  v_available BIGINT;
  v_reserve BIGINT := 0;
  v_overage BOOLEAN := false;
  v_existing public.ai_credit_reservations%ROWTYPE;
  v_id UUID;
  v_expires TIMESTAMPTZ := now() + interval '15 minutes';
  v_today DATE := (now() AT TIME ZONE 'utc')::date;
  v_week_start DATE := date_trunc('week', (now() AT TIME ZONE 'utc'))::date;
BEGIN
  IF p_user_id IS NULL
     OR p_kind NOT IN ('ai-coach','ai-coach-memory','ai-log-parse','ai-meal-suggest',
                       'ai-smart-nudges','ai-weekly-review','body-check','scan-food')
     OR p_idempotency_key IS NULL
     OR p_idempotency_key !~ '^[A-Za-z0-9._:-]{16,128}$' THEN
    RETURN QUERY SELECT 'denied'::TEXT, NULL::UUID, NULL::TEXT, 0::BIGINT, NULL::TIMESTAMPTZ;
    RETURN;
  END IF;

  -- One account's quota, idempotency, and balance decisions serialize. Row
  -- locks below additionally protect the balance/reservation rows themselves.
  PERFORM pg_advisory_xact_lock(hashtextextended(p_user_id::text, 0));

  SELECT * INTO v_existing
    FROM public.ai_credit_reservations
   WHERE user_id = p_user_id AND idempotency_key = p_idempotency_key
   FOR UPDATE;
  IF FOUND THEN
    IF v_existing.kind <> p_kind THEN
      RETURN QUERY SELECT 'conflict'::TEXT, v_existing.id, v_existing.gate,
                          v_existing.reserved_tokens, v_existing.expires_at;
    ELSE
      RETURN QUERY SELECT ('duplicate_' || v_existing.status)::TEXT, v_existing.id,
                          v_existing.gate, v_existing.reserved_tokens, v_existing.expires_at;
    END IF;
    RETURN;
  END IF;

  -- Canonical entitlement: current_tier() is defined for auth.uid(), so bind
  -- this transaction to the verified user before calling it. The function is
  -- service-role only; a client cannot choose another user here.
  PERFORM set_config('request.jwt.claim.sub', p_user_id::text, true);
  PERFORM set_config('request.jwt.claim.role', 'authenticated', true);
  v_tier := public.current_tier();
  IF v_tier NOT IN ('plus', 'max') THEN v_tier := 'free'; END IF;

  IF p_kind IN ('scan-food', 'body-check') AND v_tier = 'free' THEN
    SELECT COALESCE(SUM(calls), 0) INTO v_used
      FROM public.ai_usage
     WHERE user_id = p_user_id
       AND kind IN ('scan-food', 'body-check')
       AND day >= v_week_start AND day < v_week_start + 7;
    IF v_used >= 3 THEN
      RETURN QUERY SELECT 'denied'::TEXT, NULL::UUID, NULL::TEXT, 0::BIGINT, NULL::TIMESTAMPTZ;
      RETURN;
    END IF;
    v_limit := NULL;
  ELSIF p_kind = 'ai-weekly-review' AND v_tier = 'free' THEN
    RETURN QUERY SELECT 'denied'::TEXT, NULL::UUID, NULL::TEXT, 0::BIGINT, NULL::TIMESTAMPTZ;
    RETURN;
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

  SELECT COALESCE((SELECT calls FROM public.ai_usage
                    WHERE user_id = p_user_id AND day = v_today AND kind = p_kind), 0)
    INTO v_calls;

  IF v_limit IS NOT NULL AND v_calls >= v_limit THEN
    IF p_kind IN ('scan-food', 'body-check', 'ai-weekly-review') THEN
      RETURN QUERY SELECT 'denied'::TEXT, NULL::UUID, NULL::TEXT, 0::BIGINT, NULL::TIMESTAMPTZ;
      RETURN;
    END IF;
    v_overage := true;
    -- Hard maximum authorized charge per operation. Provider output is also
    -- bounded by each handler's max_tokens; input prompts are server-built.
    -- Usage above this cap is recorded as an anomaly and never silently
    -- charged beyond the reservation.
    v_reserve := CASE p_kind
      WHEN 'ai-coach' THEN 32768
      WHEN 'ai-log-parse' THEN 4096
      ELSE 16384
    END;

    INSERT INTO public.ai_credits (user_id, tokens_remaining, tokens_reserved)
    VALUES (p_user_id, 0, 0)
    ON CONFLICT (user_id) DO NOTHING;
    SELECT tokens_remaining INTO v_available
      FROM public.ai_credits WHERE user_id = p_user_id FOR UPDATE;
    IF COALESCE(v_available, 0) < v_reserve THEN
      RETURN QUERY SELECT 'denied'::TEXT, NULL::UUID, NULL::TEXT, 0::BIGINT, NULL::TIMESTAMPTZ;
      RETURN;
    END IF;
    UPDATE public.ai_credits
       SET tokens_remaining = tokens_remaining - v_reserve,
           tokens_reserved = tokens_reserved + v_reserve,
           updated_at = now()
     WHERE user_id = p_user_id;
  END IF;

  INSERT INTO public.ai_usage (user_id, day, kind, calls)
  VALUES (p_user_id, v_today, p_kind, 1)
  ON CONFLICT (user_id, day, kind)
  DO UPDATE SET calls = public.ai_usage.calls + 1;

  INSERT INTO public.ai_credit_reservations (
    user_id, idempotency_key, kind, gate, reserved_tokens, expires_at
  ) VALUES (
    p_user_id, p_idempotency_key, p_kind,
    CASE WHEN v_overage THEN 'overage' ELSE 'ok' END,
    v_reserve, v_expires
  ) RETURNING id INTO v_id;

  INSERT INTO public.ai_credit_ledger (reservation_id, user_id, event_type, amount_tokens)
  VALUES (v_id, p_user_id, 'reserved', v_reserve);

  RETURN QUERY SELECT 'reserved'::TEXT, v_id,
                      CASE WHEN v_overage THEN 'overage' ELSE 'ok' END,
                      v_reserve, v_expires;
END;
$$;

CREATE OR REPLACE FUNCTION public.settle_ai_operation(
  p_reservation_id UUID,
  p_user_id UUID,
  p_actual_tokens BIGINT,
  p_provider_ref TEXT DEFAULT NULL
)
RETURNS TEXT
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = public
AS $$
DECLARE
  v_r public.ai_credit_reservations%ROWTYPE;
  v_charge BIGINT;
BEGIN
  SELECT * INTO v_r FROM public.ai_credit_reservations
   WHERE id = p_reservation_id AND user_id = p_user_id FOR UPDATE;
  IF NOT FOUND THEN RETURN 'not_found'; END IF;
  IF v_r.status = 'settled' THEN RETURN 'settled'; END IF;
  IF v_r.status = 'released' THEN RETURN 'released'; END IF;

  IF p_actual_tokens IS NULL OR p_actual_tokens < 0 OR p_actual_tokens > 10000000 THEN
    UPDATE public.ai_credit_reservations
       SET status = 'uncertain', error_code = 'invalid_usage', anomaly = true, updated_at = now()
     WHERE id = v_r.id;
    INSERT INTO public.ai_credit_ledger (reservation_id, user_id, event_type, amount_tokens, error_code)
    VALUES (v_r.id, v_r.user_id, 'uncertain', v_r.reserved_tokens, 'invalid_usage')
    ON CONFLICT (reservation_id, event_type) DO NOTHING;
    RETURN 'uncertain';
  END IF;

  v_charge := CASE WHEN v_r.gate = 'overage'
                   THEN LEAST(p_actual_tokens, v_r.reserved_tokens) ELSE 0 END;

  IF v_r.reserved_tokens > 0 THEN
    UPDATE public.ai_credits
       SET tokens_reserved = tokens_reserved - v_r.reserved_tokens,
           tokens_remaining = tokens_remaining + (v_r.reserved_tokens - v_charge),
           updated_at = now()
     WHERE user_id = v_r.user_id;
    IF NOT FOUND THEN RAISE EXCEPTION 'ai_credits row missing for reservation %', v_r.id; END IF;
  END IF;

  INSERT INTO public.ai_usage (user_id, day, kind, calls, tokens, overage_tokens)
  VALUES (v_r.user_id, (v_r.created_at AT TIME ZONE 'utc')::date, v_r.kind, 0,
          p_actual_tokens, v_charge)
  ON CONFLICT (user_id, day, kind)
  DO UPDATE SET tokens = public.ai_usage.tokens + EXCLUDED.tokens,
                overage_tokens = public.ai_usage.overage_tokens + EXCLUDED.overage_tokens;

  UPDATE public.ai_credit_reservations
     SET status = 'settled', settled_tokens = p_actual_tokens,
         charged_tokens = v_charge, settled_at = now(), updated_at = now(),
         provider_ref = left(p_provider_ref, 200),
         anomaly = p_actual_tokens > v_r.reserved_tokens AND v_r.gate = 'overage',
         error_code = CASE WHEN p_actual_tokens > v_r.reserved_tokens AND v_r.gate = 'overage'
                           THEN 'usage_exceeds_reservation' ELSE NULL END
   WHERE id = v_r.id;

  INSERT INTO public.ai_credit_ledger (reservation_id, user_id, event_type, amount_tokens, error_code)
  VALUES (v_r.id, v_r.user_id, 'settled', v_charge,
          CASE WHEN p_actual_tokens > v_r.reserved_tokens AND v_r.gate = 'overage'
               THEN 'usage_exceeds_reservation' ELSE NULL END)
  ON CONFLICT (reservation_id, event_type) DO NOTHING;
  RETURN 'settled';
END;
$$;

CREATE OR REPLACE FUNCTION public.release_ai_operation(
  p_reservation_id UUID,
  p_user_id UUID,
  p_outcome TEXT,
  p_error_code TEXT DEFAULT NULL
)
RETURNS TEXT
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = public
AS $$
DECLARE
  v_r public.ai_credit_reservations%ROWTYPE;
BEGIN
  IF p_outcome NOT IN ('known_failed', 'uncertain') THEN RETURN 'invalid_outcome'; END IF;
  SELECT * INTO v_r FROM public.ai_credit_reservations
   WHERE id = p_reservation_id AND user_id = p_user_id FOR UPDATE;
  IF NOT FOUND THEN RETURN 'not_found'; END IF;
  IF v_r.status IN ('settled', 'released') THEN RETURN v_r.status; END IF;

  IF p_outcome = 'uncertain' THEN
    UPDATE public.ai_credit_reservations
       SET status = 'uncertain', error_code = left(p_error_code, 100),
           anomaly = true, updated_at = now()
     WHERE id = v_r.id;
    INSERT INTO public.ai_credit_ledger (reservation_id, user_id, event_type, amount_tokens, error_code)
    VALUES (v_r.id, v_r.user_id, 'uncertain', v_r.reserved_tokens, left(p_error_code, 100))
    ON CONFLICT (reservation_id, event_type) DO NOTHING;
    RETURN 'uncertain';
  END IF;

  IF v_r.reserved_tokens > 0 THEN
    UPDATE public.ai_credits
       SET tokens_reserved = tokens_reserved - v_r.reserved_tokens,
           tokens_remaining = tokens_remaining + v_r.reserved_tokens,
           updated_at = now()
     WHERE user_id = v_r.user_id;
    IF NOT FOUND THEN RAISE EXCEPTION 'ai_credits row missing for reservation %', v_r.id; END IF;
  END IF;

  -- A known provider failure did not consume the call allowance.
  UPDATE public.ai_usage
     SET calls = GREATEST(calls - 1, 0)
   WHERE user_id = v_r.user_id
     AND day = (v_r.created_at AT TIME ZONE 'utc')::date
     AND kind = v_r.kind;

  UPDATE public.ai_credit_reservations
     SET status = 'released', released_at = now(), updated_at = now(),
         error_code = left(p_error_code, 100)
   WHERE id = v_r.id;
  INSERT INTO public.ai_credit_ledger (reservation_id, user_id, event_type, amount_tokens, error_code)
  VALUES (v_r.id, v_r.user_id, 'released', v_r.reserved_tokens, left(p_error_code, 100))
  ON CONFLICT (reservation_id, event_type) DO NOTHING;
  RETURN 'released';
END;
$$;

-- Recovery never guesses: expired in-flight work becomes uncertain and keeps
-- its hold until provider evidence allows settle or known-failed release.
CREATE OR REPLACE FUNCTION public.reconcile_expired_ai_reservations(p_limit INTEGER DEFAULT 100)
RETURNS INTEGER
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = public
AS $$
DECLARE
  v_count INTEGER;
BEGIN
  WITH expired AS (
    SELECT id, user_id, reserved_tokens
      FROM public.ai_credit_reservations
     WHERE status = 'reserved' AND expires_at <= now()
     ORDER BY expires_at
     LIMIT LEAST(GREATEST(COALESCE(p_limit, 100), 1), 1000)
     FOR UPDATE SKIP LOCKED
  ), updated AS (
    UPDATE public.ai_credit_reservations r
       SET status = 'uncertain', error_code = 'reservation_expired', anomaly = true, updated_at = now()
      FROM expired e WHERE r.id = e.id
    RETURNING r.id, r.user_id, r.reserved_tokens
  )
  INSERT INTO public.ai_credit_ledger (reservation_id, user_id, event_type, amount_tokens, error_code)
  SELECT id, user_id, 'uncertain', reserved_tokens, 'reservation_expired' FROM updated
  ON CONFLICT (reservation_id, event_type) DO NOTHING;
  GET DIAGNOSTICS v_count = ROW_COUNT;
  RETURN v_count;
END;
$$;

REVOKE ALL ON FUNCTION public.reserve_ai_operation(UUID, TEXT, TEXT) FROM PUBLIC, anon, authenticated;
REVOKE ALL ON FUNCTION public.settle_ai_operation(UUID, UUID, BIGINT, TEXT) FROM PUBLIC, anon, authenticated;
REVOKE ALL ON FUNCTION public.release_ai_operation(UUID, UUID, TEXT, TEXT) FROM PUBLIC, anon, authenticated;
REVOKE ALL ON FUNCTION public.reconcile_expired_ai_reservations(INTEGER) FROM PUBLIC, anon, authenticated;
GRANT EXECUTE ON FUNCTION public.reserve_ai_operation(UUID, TEXT, TEXT) TO service_role;
GRANT EXECUTE ON FUNCTION public.settle_ai_operation(UUID, UUID, BIGINT, TEXT) TO service_role;
GRANT EXECUTE ON FUNCTION public.release_ai_operation(UUID, UUID, TEXT, TEXT) TO service_role;
GRANT EXECUTE ON FUNCTION public.reconcile_expired_ai_reservations(INTEGER) TO service_role;

-- Legacy paths are no longer client-callable. spend_ai_tokens is retained
-- only as a fail-closed compatibility stub; trusted code must settle a
-- reservation instead of supplying an arbitrary debit.
CREATE OR REPLACE FUNCTION public.spend_ai_tokens(p_kind TEXT, p_tokens BIGINT, p_overage BOOLEAN)
RETURNS VOID
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = public
AS $$
BEGIN
  RAISE EXCEPTION 'spend_ai_tokens deprecated: settle an ai_credit_reservation';
END;
$$;

REVOKE ALL ON FUNCTION public.ai_gate(TEXT) FROM PUBLIC, anon, authenticated;
REVOKE ALL ON FUNCTION public.claim_ai_call(TEXT) FROM PUBLIC, anon, authenticated;
REVOKE ALL ON FUNCTION public.spend_ai_tokens(TEXT, BIGINT, BOOLEAN) FROM PUBLIC, anon, authenticated;
GRANT EXECUTE ON FUNCTION public.spend_ai_tokens(TEXT, BIGINT, BOOLEAN) TO service_role;
