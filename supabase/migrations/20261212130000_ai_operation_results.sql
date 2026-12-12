-- AI result recovery on duplicate operations (source-only; no production migration).
--
-- Since PR B an identical retry of a logical operation answers 409 and never
-- dispatches again; when the first response was lost on the wire the user lost
-- the answer they were charged for. This stores the final response of each
-- one-shot AI operation, ENCRYPTED by the Edge Function (AES-256-GCM, key in
-- the function secret `ASCND_RESULT_KEY`; the database never sees plaintext or
-- the key), so an identical retry gets the same answer back with no provider
-- call, no quota burn and no credit movement.
--
-- Decisions (Kiệt, 2026-12-12, apps/ios/docs/AI_RESULT_RECOVERY_DESIGN.md):
--   D1 keep 24 h · D2 encrypted body · D3 the seven one-shot kinds ·
--   D4 ai-coach excluded · D5 cascades with the account.
--
-- Stored AFTER the handler builds its response (settlement happens earlier,
-- inside recordTokens), only for a reservation already settled or uncertain
-- (the provider answered). Storing is best-effort: a failure never blocks the
-- response; the retry then gets today's 409.
--
-- Tiếng Việt: lưu câu trả lời AI (đã mã hoá ở Edge Function) 24 giờ để lượt
-- gửi trùng nhận lại đúng kết quả, không gọi AI / đốt lượt / trừ credits lần hai.

CREATE TABLE IF NOT EXISTS public.ai_operation_results (
  reservation_id UUID PRIMARY KEY REFERENCES public.ai_credit_reservations(id) ON DELETE CASCADE,
  user_id UUID NOT NULL REFERENCES auth.users(id) ON DELETE CASCADE,
  kind TEXT NOT NULL CHECK (kind IN (
    'scan-food', 'ai-meal-suggest', 'ai-weekly-review', 'body-check',
    'ai-log-parse', 'ai-smart-nudges', 'ai-coach-memory')),
  -- iv (12 bytes) || AES-GCM ciphertext+tag of the UTF-8 response body.
  body_ciphertext BYTEA NOT NULL CHECK (octet_length(body_ciphertext) BETWEEN 29 AND 98304),
  -- SHA-256 hex of the PLAINTEXT body: integrity check after decryption.
  body_sha256 TEXT NOT NULL CHECK (body_sha256 ~ '^[0-9a-f]{64}$'),
  key_id TEXT NOT NULL CHECK (key_id ~ '^[A-Za-z0-9._-]{1,32}$'),
  created_at TIMESTAMPTZ NOT NULL DEFAULT now(),
  expires_at TIMESTAMPTZ NOT NULL DEFAULT now() + interval '24 hours',
  CHECK (expires_at > created_at AND expires_at <= created_at + interval '24 hours')
);

CREATE INDEX IF NOT EXISTS ai_operation_results_expires_idx
  ON public.ai_operation_results (expires_at);
CREATE INDEX IF NOT EXISTS ai_operation_results_user_idx
  ON public.ai_operation_results (user_id);

ALTER TABLE public.ai_operation_results ENABLE ROW LEVEL SECURITY;
ALTER TABLE public.ai_operation_results FORCE ROW LEVEL SECURITY;
-- No policy: clients never read results directly (they get them back only by
-- replaying their own operation). Supabase's default privileges grant
-- service_role ALL, so revoke explicitly and grant back only what it needs.
REVOKE ALL ON TABLE public.ai_operation_results FROM PUBLIC, anon, authenticated, service_role;
-- Service role may read and insert (as for the other server-only ledgers);
-- rows are never edited, and only the purge RPC or the account cascade deletes.
GRANT SELECT, INSERT ON TABLE public.ai_operation_results TO service_role;

-- 'stored' | 'exists' (first write wins) | 'not_found' | 'not_answered'
-- (reservation still reserved, or released: no provider answer to keep) |
-- 'excluded_kind' | 'invalid'.
CREATE OR REPLACE FUNCTION public.store_ai_operation_result(
  p_reservation_id UUID,
  p_user_id UUID,
  p_body_ciphertext BYTEA,
  p_body_sha256 TEXT,
  p_key_id TEXT
)
RETURNS TEXT
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = public
AS $$
DECLARE
  v_r public.ai_credit_reservations%ROWTYPE;
BEGIN
  IF p_reservation_id IS NULL OR p_user_id IS NULL
     OR p_body_ciphertext IS NULL OR octet_length(p_body_ciphertext) NOT BETWEEN 29 AND 98304
     OR p_body_sha256 IS NULL OR p_body_sha256 !~ '^[0-9a-f]{64}$'
     OR p_key_id IS NULL OR p_key_id !~ '^[A-Za-z0-9._-]{1,32}$' THEN
    RETURN 'invalid';
  END IF;
  SELECT * INTO v_r FROM public.ai_credit_reservations
   WHERE id = p_reservation_id AND user_id = p_user_id FOR UPDATE;
  IF NOT FOUND THEN RETURN 'not_found'; END IF;
  IF v_r.kind NOT IN ('scan-food', 'ai-meal-suggest', 'ai-weekly-review', 'body-check',
                      'ai-log-parse', 'ai-smart-nudges', 'ai-coach-memory') THEN
    RETURN 'excluded_kind';
  END IF;
  IF v_r.status NOT IN ('settled', 'uncertain') THEN RETURN 'not_answered'; END IF;
  INSERT INTO public.ai_operation_results (
    reservation_id, user_id, kind, body_ciphertext, body_sha256, key_id
  ) VALUES (
    v_r.id, v_r.user_id, v_r.kind, p_body_ciphertext, p_body_sha256, p_key_id
  ) ON CONFLICT (reservation_id) DO NOTHING;
  IF NOT FOUND THEN RETURN 'exists'; END IF;
  RETURN 'stored';
END;
$$;

-- Lookup for a duplicate operation, always by the verified user id + the
-- reservation id aiGate returned. state:
--   ready       — unexpired result (body returned)
--   in_progress — reservation still `reserved` (first call not finished)
--   gone        — anything else (expired, released, uncertain/settled without
--                 a stored result, other user, unknown id): today's 409.
CREATE OR REPLACE FUNCTION public.fetch_ai_operation_result(
  p_user_id UUID,
  p_reservation_id UUID
)
RETURNS TABLE (state TEXT, body_ciphertext BYTEA, body_sha256 TEXT, key_id TEXT)
LANGUAGE plpgsql
STABLE
SECURITY DEFINER
SET search_path = public
AS $$
DECLARE
  v_res public.ai_operation_results%ROWTYPE;
  v_status TEXT;
BEGIN
  SELECT * INTO v_res FROM public.ai_operation_results o
   WHERE o.reservation_id = p_reservation_id AND o.user_id = p_user_id
     AND o.expires_at > now();
  IF FOUND THEN
    RETURN QUERY SELECT 'ready'::TEXT, v_res.body_ciphertext, v_res.body_sha256, v_res.key_id;
    RETURN;
  END IF;
  SELECT r.status INTO v_status FROM public.ai_credit_reservations r
   WHERE r.id = p_reservation_id AND r.user_id = p_user_id;
  RETURN QUERY SELECT CASE WHEN v_status = 'reserved' THEN 'in_progress' ELSE 'gone' END::TEXT,
                      NULL::BYTEA, NULL::TEXT, NULL::TEXT;
END;
$$;

-- Bounded sweep of expired results; run with the reconcile schedule.
CREATE OR REPLACE FUNCTION public.purge_expired_ai_operation_results(p_limit INTEGER DEFAULT 1000)
RETURNS INTEGER
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = public
AS $$
DECLARE
  v_n INTEGER;
BEGIN
  DELETE FROM public.ai_operation_results
   WHERE reservation_id IN (
     SELECT reservation_id FROM public.ai_operation_results
      WHERE expires_at <= now()
      ORDER BY expires_at
      LIMIT GREATEST(LEAST(COALESCE(p_limit, 1000), 10000), 1));
  GET DIAGNOSTICS v_n = ROW_COUNT;
  RETURN v_n;
END;
$$;

REVOKE ALL ON FUNCTION public.store_ai_operation_result(UUID, UUID, BYTEA, TEXT, TEXT) FROM PUBLIC, anon, authenticated;
REVOKE ALL ON FUNCTION public.fetch_ai_operation_result(UUID, UUID) FROM PUBLIC, anon, authenticated;
REVOKE ALL ON FUNCTION public.purge_expired_ai_operation_results(INTEGER) FROM PUBLIC, anon, authenticated;
GRANT EXECUTE ON FUNCTION public.store_ai_operation_result(UUID, UUID, BYTEA, TEXT, TEXT) TO service_role;
GRANT EXECUTE ON FUNCTION public.fetch_ai_operation_result(UUID, UUID) TO service_role;
GRANT EXECUTE ON FUNCTION public.purge_expired_ai_operation_results(INTEGER) TO service_role;
