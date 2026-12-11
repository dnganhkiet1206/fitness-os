-- Phase D.3 PR B — logical-operation idempotency (source-only).
--
-- A logical key is now bound to kind + SHA-256(canonical request body).
-- Identical replay returns duplicate_<status>; another kind/payload returns
-- conflict. Neither path dispatches, burns quota, or moves credits. Legacy
-- reservations have NULL fingerprint and therefore conflict on replay rather
-- than being guessed identical. No balance/refund/policy semantics change.
--
-- Deploy coupling: apply together with all eight AI Edge Functions and
-- _shared/guard.ts. The old 3-argument RPC is dropped, so old functions fail
-- closed; new functions fail closed without this migration.

ALTER TABLE public.ai_credit_reservations
  ADD COLUMN payload_fingerprint TEXT
  CHECK (payload_fingerprint IS NULL OR payload_fingerprint ~ '^[0-9a-f]{64}$');

COMMENT ON COLUMN public.ai_credit_reservations.payload_fingerprint IS
  'SHA-256 of kind + canonical JSON request body; payload itself is not stored. NULL only for pre-PR-B reservations.';

DROP FUNCTION public.reserve_ai_operation(UUID, TEXT, TEXT);

CREATE FUNCTION public.reserve_ai_operation(
  p_user_id UUID,
  p_kind TEXT,
  p_idempotency_key TEXT,
  p_payload_fingerprint TEXT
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
     OR p_idempotency_key !~ '^[A-Za-z0-9._:-]{16,128}$'
     OR p_payload_fingerprint IS NULL
     OR p_payload_fingerprint !~ '^[0-9a-f]{64}$' THEN
    RETURN QUERY SELECT 'denied'::TEXT, NULL::UUID, NULL::TEXT, 0::BIGINT, NULL::TIMESTAMPTZ;
    RETURN;
  END IF;

  -- One account's quota, idempotency, and balance decisions serialize. Row
  -- locks below additionally protect the balance/reservation rows themselves.
  PERFORM pg_advisory_xact_lock(hashtextextended(p_user_id::text, 0));

  -- Opportunistic expiry reconciliation for THIS user, bounded: expired
  -- in-flight reservations become uncertain/anomaly and keep their hold
  -- (never auto-refund — the provider may have billed). Doing it on reserve
  -- means a stranded hold is surfaced by the user's next operation instead
  -- of waiting for an operator job that may not exist; the bound (20,
  -- oldest first) keeps reserve latency predictable, and SKIP LOCKED keeps
  -- it from queueing behind a concurrent settle/release. Runs before the
  -- idempotency lookup so a replayed expired key reports duplicate_uncertain
  -- rather than duplicate_reserved.
  WITH expired AS (
    SELECT r.id
      FROM public.ai_credit_reservations r
     WHERE r.user_id = p_user_id
       AND r.status = 'reserved'
       AND r.expires_at <= now()
     ORDER BY r.expires_at
     LIMIT 20
     FOR UPDATE SKIP LOCKED
  ), updated AS (
    UPDATE public.ai_credit_reservations r
       SET status = 'uncertain', error_code = 'reservation_expired',
           anomaly = true, updated_at = now()
      FROM expired e WHERE r.id = e.id
    RETURNING r.id, r.user_id, r.reserved_tokens
  )
  INSERT INTO public.ai_credit_ledger (reservation_id, user_id, event_type, amount_tokens, error_code)
  SELECT u.id, u.user_id, 'uncertain', u.reserved_tokens, 'reservation_expired' FROM updated u
  ON CONFLICT ON CONSTRAINT ai_credit_ledger_reservation_id_event_type_key DO NOTHING;

  SELECT * INTO v_existing
    FROM public.ai_credit_reservations
   WHERE user_id = p_user_id AND idempotency_key = p_idempotency_key
   FOR UPDATE;
  IF FOUND THEN
    IF v_existing.kind <> p_kind
       OR v_existing.payload_fingerprint IS NULL
       OR v_existing.payload_fingerprint <> p_payload_fingerprint THEN
      -- Key reuse for another operation is evidence, not a new movement:
      -- flag it, but never dispatch, burn quota, or move credits again.
      UPDATE public.ai_credit_reservations
         SET anomaly = true, updated_at = now()
       WHERE id = v_existing.id AND NOT anomaly;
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
    user_id, idempotency_key, payload_fingerprint, kind, gate, reserved_tokens, expires_at
  ) VALUES (
    p_user_id, p_idempotency_key, p_payload_fingerprint, p_kind,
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


REVOKE ALL ON FUNCTION public.reserve_ai_operation(UUID, TEXT, TEXT, TEXT)
  FROM PUBLIC, anon, authenticated;
GRANT EXECUTE ON FUNCTION public.reserve_ai_operation(UUID, TEXT, TEXT, TEXT)
  TO service_role;
