-- PR A: provider-attempt evidence capture.
--
-- Provider attempts are evidence about what ASCND may have dispatched and
-- what a provider reported. They are not user-credit movements: recording an
-- attempt never changes ai_credits, a reservation hold, quota, refund, or
-- entitlement state. Unknown provider cost stays NULL/unknown, never zero.
--
-- Deploy coupling: apply together with all eight AI Edge Functions and
-- _shared/{ai,guard}.ts. New functions fail closed before provider dispatch
-- if attempt evidence cannot be persisted; old functions would dispatch
-- without evidence after this migration, so do not deploy them against it.

CREATE TABLE IF NOT EXISTS public.ai_credit_provider_attempts (
  id UUID PRIMARY KEY,
  reservation_id UUID NOT NULL REFERENCES public.ai_credit_reservations(id) ON DELETE CASCADE,
  user_id UUID NOT NULL REFERENCES auth.users(id) ON DELETE CASCADE,
  attempt_number INTEGER NOT NULL CHECK (attempt_number > 0),
  provider_slot INTEGER NOT NULL CHECK (provider_slot BETWEEN 1 AND 3),
  provider_label TEXT NOT NULL CHECK (char_length(provider_label) BETWEEN 1 AND 64),
  model TEXT NOT NULL CHECK (char_length(model) BETWEEN 1 AND 200),
  dispatch_state TEXT NOT NULL DEFAULT 'created'
    CHECK (dispatch_state IN ('created', 'dispatching', 'accepted', 'completed', 'rejected', 'unknown', 'reconciled')),
  provider_request_id TEXT CHECK (provider_request_id IS NULL OR char_length(provider_request_id) <= 200),
  provider_idempotency_key TEXT CHECK (
    provider_idempotency_key IS NULL OR char_length(provider_idempotency_key) BETWEEN 16 AND 128
  ),
  http_status INTEGER CHECK (http_status IS NULL OR http_status BETWEEN 100 AND 599),
  error_category TEXT CHECK (error_category IS NULL OR char_length(error_category) <= 100),
  prompt_tokens BIGINT CHECK (prompt_tokens IS NULL OR prompt_tokens >= 0),
  completion_tokens BIGINT CHECK (completion_tokens IS NULL OR completion_tokens >= 0),
  total_tokens BIGINT CHECK (total_tokens IS NULL OR total_tokens >= 0),
  usage_state TEXT NOT NULL DEFAULT 'unknown'
    CHECK (usage_state IN ('unknown', 'reported', 'unavailable', 'conflicting')),
  cost_state TEXT NOT NULL DEFAULT 'unknown'
    CHECK (cost_state IN ('unknown', 'estimated', 'reported', 'billed', 'non_billable_proven')),
  provider_cost_minor BIGINT CHECK (provider_cost_minor IS NULL OR provider_cost_minor >= 0),
  provider_cost_currency TEXT CHECK (
    provider_cost_currency IS NULL OR provider_cost_currency ~ '^[A-Z]{3}$'
  ),
  evidence_ref TEXT CHECK (evidence_ref IS NULL OR char_length(evidence_ref) <= 500),
  anomaly BOOLEAN NOT NULL DEFAULT false,
  dispatched_at TIMESTAMPTZ,
  headers_at TIMESTAMPTZ,
  completed_at TIMESTAMPTZ,
  created_at TIMESTAMPTZ NOT NULL DEFAULT now(),
  updated_at TIMESTAMPTZ NOT NULL DEFAULT now(),
  UNIQUE (reservation_id, attempt_number),
  CHECK (usage_state <> 'reported' OR total_tokens IS NOT NULL),
  CHECK (usage_state NOT IN ('unknown', 'unavailable') OR
    (prompt_tokens IS NULL AND completion_tokens IS NULL AND total_tokens IS NULL)),
  CHECK (cost_state <> 'unknown' OR provider_cost_minor IS NULL),
  CHECK (cost_state NOT IN ('estimated', 'reported', 'billed') OR
    (provider_cost_minor IS NOT NULL AND provider_cost_currency IS NOT NULL)),
  CHECK (dispatch_state = 'created' OR dispatched_at IS NOT NULL),
  CHECK (dispatch_state NOT IN ('accepted', 'completed') OR headers_at IS NOT NULL),
  CHECK (dispatch_state NOT IN ('completed', 'rejected', 'reconciled') OR completed_at IS NOT NULL)
);

CREATE INDEX IF NOT EXISTS ai_credit_provider_attempts_unknown_idx
  ON public.ai_credit_provider_attempts (dispatch_state, dispatched_at)
  WHERE dispatch_state IN ('dispatching', 'accepted', 'unknown');
CREATE INDEX IF NOT EXISTS ai_credit_provider_attempts_request_idx
  ON public.ai_credit_provider_attempts (provider_request_id)
  WHERE provider_request_id IS NOT NULL;
CREATE INDEX IF NOT EXISTS ai_credit_provider_attempts_user_created_idx
  ON public.ai_credit_provider_attempts (user_id, created_at DESC);

ALTER TABLE public.ai_credit_provider_attempts ENABLE ROW LEVEL SECURITY;
ALTER TABLE public.ai_credit_provider_attempts FORCE ROW LEVEL SECURITY;
REVOKE ALL ON TABLE public.ai_credit_provider_attempts FROM PUBLIC, anon, authenticated;
GRANT SELECT, INSERT, UPDATE ON TABLE public.ai_credit_provider_attempts TO service_role;

-- Begin one attempt before dispatch. The caller supplies the attempt UUID so
-- an RPC retry after a lost response is idempotent: the same identity can
-- never create a second attempt. The reservation row lock serializes
-- attempt_number allocation for concurrent fallback/retry paths.
CREATE OR REPLACE FUNCTION public.begin_ai_provider_attempt(
  p_attempt_id UUID,
  p_reservation_id UUID,
  p_user_id UUID,
  p_provider_slot INTEGER,
  p_provider_label TEXT,
  p_model TEXT
)
RETURNS TABLE (status TEXT, attempt_id UUID, attempt_number INTEGER)
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = public
AS $$
DECLARE
  v_reservation public.ai_credit_reservations%ROWTYPE;
  v_existing public.ai_credit_provider_attempts%ROWTYPE;
  v_number INTEGER;
BEGIN
  IF p_attempt_id IS NULL OR p_reservation_id IS NULL OR p_user_id IS NULL
     OR p_provider_slot NOT BETWEEN 1 AND 3
     OR p_provider_label IS NULL OR char_length(p_provider_label) NOT BETWEEN 1 AND 64
     OR p_model IS NULL OR char_length(p_model) NOT BETWEEN 1 AND 200 THEN
    RETURN QUERY SELECT 'denied'::TEXT, NULL::UUID, NULL::INTEGER;
    RETURN;
  END IF;

  SELECT * INTO v_reservation
    FROM public.ai_credit_reservations
   WHERE id = p_reservation_id AND user_id = p_user_id
   FOR UPDATE;
  IF NOT FOUND OR v_reservation.status NOT IN ('reserved', 'uncertain') THEN
    RETURN QUERY SELECT 'denied'::TEXT, NULL::UUID, NULL::INTEGER;
    RETURN;
  END IF;

  SELECT * INTO v_existing
    FROM public.ai_credit_provider_attempts
   WHERE id = p_attempt_id
   FOR UPDATE;
  IF FOUND THEN
    IF v_existing.reservation_id = p_reservation_id
       AND v_existing.user_id = p_user_id
       AND v_existing.provider_slot = p_provider_slot
       AND v_existing.provider_label = p_provider_label
       AND v_existing.model = p_model THEN
      RETURN QUERY SELECT 'duplicate'::TEXT, v_existing.id, v_existing.attempt_number;
    ELSE
      RETURN QUERY SELECT 'conflict'::TEXT, v_existing.id, v_existing.attempt_number;
    END IF;
    RETURN;
  END IF;

  SELECT COALESCE(MAX(a.attempt_number), 0) + 1 INTO v_number
    FROM public.ai_credit_provider_attempts a
   WHERE a.reservation_id = p_reservation_id;

  INSERT INTO public.ai_credit_provider_attempts (
    id, reservation_id, user_id, attempt_number, provider_slot, provider_label, model
  ) VALUES (
    p_attempt_id, p_reservation_id, p_user_id, v_number,
    p_provider_slot, p_provider_label, p_model
  );
  RETURN QUERY SELECT 'created'::TEXT, p_attempt_id, v_number;
END;
$$;

-- Transition created -> dispatching immediately before fetch. Idempotent for
-- the same attempt; any later state is a conflict, not a second dispatch.
CREATE OR REPLACE FUNCTION public.mark_ai_provider_attempt_dispatching(
  p_attempt_id UUID,
  p_user_id UUID
)
RETURNS TEXT
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = public
AS $$
DECLARE
  v_attempt public.ai_credit_provider_attempts%ROWTYPE;
BEGIN
  SELECT * INTO v_attempt
    FROM public.ai_credit_provider_attempts
   WHERE id = p_attempt_id AND user_id = p_user_id
   FOR UPDATE;
  IF NOT FOUND THEN RETURN 'not_found'; END IF;
  IF v_attempt.dispatch_state = 'dispatching' THEN RETURN 'duplicate'; END IF;
  IF v_attempt.dispatch_state <> 'created' THEN RETURN 'conflict'; END IF;
  UPDATE public.ai_credit_provider_attempts
     SET dispatch_state = 'dispatching', dispatched_at = now(), updated_at = now()
   WHERE id = p_attempt_id;
  RETURN 'dispatching';
END;
$$;

-- Record response/usage/cost evidence idempotently. Same evidence is a
-- no-op; conflicting non-null evidence flags an anomaly and never overwrites
-- the first recorded value. This RPC deliberately does not touch credits.
CREATE OR REPLACE FUNCTION public.record_ai_provider_attempt_evidence(
  p_attempt_id UUID,
  p_user_id UUID,
  p_dispatch_state TEXT,
  p_provider_request_id TEXT DEFAULT NULL,
  p_http_status INTEGER DEFAULT NULL,
  p_error_category TEXT DEFAULT NULL,
  p_prompt_tokens BIGINT DEFAULT NULL,
  p_completion_tokens BIGINT DEFAULT NULL,
  p_total_tokens BIGINT DEFAULT NULL,
  p_usage_state TEXT DEFAULT 'unknown',
  p_cost_state TEXT DEFAULT 'unknown',
  p_provider_cost_minor BIGINT DEFAULT NULL,
  p_provider_cost_currency TEXT DEFAULT NULL,
  p_evidence_ref TEXT DEFAULT NULL
)
RETURNS TEXT
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = public
AS $$
DECLARE
  v_attempt public.ai_credit_provider_attempts%ROWTYPE;
  v_legal BOOLEAN;
BEGIN
  IF p_dispatch_state NOT IN ('accepted', 'completed', 'rejected', 'unknown', 'reconciled')
     OR p_usage_state NOT IN ('unknown', 'reported', 'unavailable', 'conflicting')
     OR p_cost_state NOT IN ('unknown', 'estimated', 'reported', 'billed', 'non_billable_proven')
     OR (p_http_status IS NOT NULL AND p_http_status NOT BETWEEN 100 AND 599)
     OR COALESCE(p_prompt_tokens, 0) < 0
     OR COALESCE(p_completion_tokens, 0) < 0
     OR COALESCE(p_total_tokens, 0) < 0
     OR COALESCE(p_provider_cost_minor, 0) < 0
     OR (p_usage_state = 'reported' AND p_total_tokens IS NULL)
     OR (p_usage_state IN ('unknown', 'unavailable') AND
         (p_prompt_tokens IS NOT NULL OR p_completion_tokens IS NOT NULL OR p_total_tokens IS NOT NULL))
     OR (p_cost_state = 'unknown' AND p_provider_cost_minor IS NOT NULL)
     OR (p_cost_state IN ('estimated', 'reported', 'billed') AND
         (p_provider_cost_minor IS NULL OR p_provider_cost_currency IS NULL)) THEN
    RETURN 'invalid';
  END IF;

  SELECT * INTO v_attempt
    FROM public.ai_credit_provider_attempts
   WHERE id = p_attempt_id AND user_id = p_user_id
   FOR UPDATE;
  IF NOT FOUND THEN RETURN 'not_found'; END IF;

  v_legal := CASE v_attempt.dispatch_state
    WHEN 'created' THEN false
    WHEN 'dispatching' THEN p_dispatch_state IN ('accepted', 'completed', 'rejected', 'unknown')
    WHEN 'accepted' THEN p_dispatch_state IN ('accepted', 'completed', 'rejected', 'unknown')
    WHEN 'unknown' THEN p_dispatch_state IN ('unknown', 'completed', 'rejected', 'reconciled')
    WHEN 'completed' THEN p_dispatch_state IN ('completed', 'reconciled')
    WHEN 'rejected' THEN p_dispatch_state IN ('rejected', 'reconciled')
    WHEN 'reconciled' THEN p_dispatch_state = 'reconciled'
    ELSE false
  END;
  IF NOT v_legal THEN RETURN 'conflict'; END IF;

  IF (v_attempt.provider_request_id IS NOT NULL AND p_provider_request_id IS NOT NULL
        AND v_attempt.provider_request_id <> left(p_provider_request_id, 200))
     OR (v_attempt.http_status IS NOT NULL AND p_http_status IS NOT NULL
        AND v_attempt.http_status <> p_http_status)
     OR (v_attempt.prompt_tokens IS NOT NULL AND p_prompt_tokens IS NOT NULL
        AND v_attempt.prompt_tokens <> p_prompt_tokens)
     OR (v_attempt.completion_tokens IS NOT NULL AND p_completion_tokens IS NOT NULL
        AND v_attempt.completion_tokens <> p_completion_tokens)
     OR (v_attempt.total_tokens IS NOT NULL AND p_total_tokens IS NOT NULL
        AND v_attempt.total_tokens <> p_total_tokens)
     OR (v_attempt.usage_state = 'reported' AND p_usage_state IN ('unavailable', 'conflicting'))
     OR (v_attempt.cost_state <> 'unknown' AND p_cost_state <> 'unknown'
        AND (v_attempt.cost_state <> p_cost_state
             OR v_attempt.provider_cost_minor IS DISTINCT FROM p_provider_cost_minor
             OR v_attempt.provider_cost_currency IS DISTINCT FROM p_provider_cost_currency)) THEN
    UPDATE public.ai_credit_provider_attempts
       SET anomaly = true,
           usage_state = CASE WHEN p_usage_state = 'conflicting' THEN 'conflicting' ELSE usage_state END,
           evidence_ref = COALESCE(evidence_ref, left(p_evidence_ref, 500)),
           updated_at = now()
     WHERE id = p_attempt_id;
    RETURN 'conflict';
  END IF;

  UPDATE public.ai_credit_provider_attempts
     SET dispatch_state = p_dispatch_state,
         provider_request_id = COALESCE(provider_request_id, left(p_provider_request_id, 200)),
         http_status = COALESCE(http_status, p_http_status),
         error_category = COALESCE(left(p_error_category, 100), error_category),
         prompt_tokens = COALESCE(prompt_tokens, p_prompt_tokens),
         completion_tokens = COALESCE(completion_tokens, p_completion_tokens),
         total_tokens = COALESCE(total_tokens, p_total_tokens),
         usage_state = CASE
           WHEN usage_state = 'reported' THEN 'reported'
           WHEN p_usage_state <> 'unknown' THEN p_usage_state
           ELSE usage_state END,
         cost_state = CASE WHEN cost_state <> 'unknown' THEN cost_state ELSE p_cost_state END,
         provider_cost_minor = COALESCE(provider_cost_minor, p_provider_cost_minor),
         provider_cost_currency = COALESCE(provider_cost_currency, p_provider_cost_currency),
         evidence_ref = COALESCE(evidence_ref, left(p_evidence_ref, 500)),
         headers_at = CASE
           WHEN p_dispatch_state IN ('accepted', 'completed') THEN COALESCE(headers_at, now())
           ELSE headers_at END,
         completed_at = CASE
           WHEN p_dispatch_state IN ('completed', 'rejected', 'reconciled')
             THEN COALESCE(completed_at, now())
           ELSE completed_at END,
         updated_at = now()
   WHERE id = p_attempt_id;
  RETURN 'recorded';
END;
$$;

REVOKE ALL ON FUNCTION public.begin_ai_provider_attempt(UUID, UUID, UUID, INTEGER, TEXT, TEXT)
  FROM PUBLIC, anon, authenticated;
REVOKE ALL ON FUNCTION public.mark_ai_provider_attempt_dispatching(UUID, UUID)
  FROM PUBLIC, anon, authenticated;
REVOKE ALL ON FUNCTION public.record_ai_provider_attempt_evidence(
  UUID, UUID, TEXT, TEXT, INTEGER, TEXT, BIGINT, BIGINT, BIGINT, TEXT, TEXT, BIGINT, TEXT, TEXT)
  FROM PUBLIC, anon, authenticated;
GRANT EXECUTE ON FUNCTION public.begin_ai_provider_attempt(UUID, UUID, UUID, INTEGER, TEXT, TEXT)
  TO service_role;
GRANT EXECUTE ON FUNCTION public.mark_ai_provider_attempt_dispatching(UUID, UUID)
  TO service_role;
GRANT EXECUTE ON FUNCTION public.record_ai_provider_attempt_evidence(
  UUID, UUID, TEXT, TEXT, INTEGER, TEXT, BIGINT, BIGINT, BIGINT, TEXT, TEXT, BIGINT, TEXT, TEXT)
  TO service_role;
