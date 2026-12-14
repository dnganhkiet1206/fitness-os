-- PR C — AI credit movement ledger (substrate only; source-only, no production migration).
--
-- Until now only reservations moved `ai_credits` (reserve → settle / release),
-- and nothing recorded WHY a balance exists: there was no issuance, refund,
-- revoke, expiry or adjustment event, so a balance could not be reconstructed
-- or audited (CRITICAL_CREDITS_BUGFIX_AUDIT_2026-12-10, D3-01 / D3-04).
--
-- This migration adds:
--   1. `ai_credit_movements`: append-only, typed, signed balance movements with
--      source, source reference, reason, actor and a per-user idempotency key.
--   2. `post_ai_credit_movement(...)`: the ONLY path that changes
--      `tokens_remaining` outside reservations. Service-role only; atomic with
--      the balance row lock; idempotent (same key + same content = duplicate,
--      same key + other content = conflict, nothing moves).
--   3. `ai_credit_invariant_report(limit)`: per user,
--        tokens_remaining + tokens_reserved
--          = Σ movements (opening_balance included) − Σ settled charged_tokens
--      and lists every user where that does not hold.
--
-- Policy-neutral on purpose: no amounts, prices, grant schedule, expiry dates,
-- lots / buckets, or refund-after-spend policy. Those are owner decisions.
-- `opening_balance` records a pre-existing (legacy) balance WITHOUT changing
-- it and must match the unexplained amount exactly; the backfill that posts it
-- (PR D dry-run / backfill) is NOT run here.
--
-- Deletion: movements cascade from auth.users like the rest of the credits
-- tables; retention / tombstone policy stays an owner/legal decision.
--
-- Tiếng Việt: nền sổ biến động credits — thêm bảng biến động có loại, chiều,
-- nguồn, lý do, khoá chống trùng; một RPC duy nhất đổi số dư ngoài giữ chỗ;
-- hàm đối soát bất biến. Không đặt số lượng, giá, hạn, lô — Kiệt quyết.

CREATE TABLE IF NOT EXISTS public.ai_credit_movements (
  id UUID PRIMARY KEY DEFAULT gen_random_uuid(),
  user_id UUID NOT NULL REFERENCES auth.users(id) ON DELETE CASCADE,
  movement_type TEXT NOT NULL CHECK (movement_type IN (
    'opening_balance', 'issuance', 'refund', 'revoke', 'expiry', 'adjustment')),
  -- Signed: credits in > 0, credits out < 0. `opening_balance` explains an
  -- existing balance (> 0) and does not change it.
  amount_tokens BIGINT NOT NULL CHECK (amount_tokens <> 0 AND abs(amount_tokens) <= 1000000000),
  source TEXT NOT NULL CHECK (source IN ('apple', 'admin', 'system', 'migration')),
  source_ref TEXT CHECK (source_ref IS NULL OR char_length(source_ref) BETWEEN 1 AND 200),
  reason TEXT CHECK (reason IS NULL OR char_length(reason) BETWEEN 1 AND 200),
  actor TEXT CHECK (actor IS NULL OR char_length(actor) BETWEEN 1 AND 100),
  idempotency_key TEXT NOT NULL CHECK (char_length(idempotency_key) BETWEEN 16 AND 128),
  -- `tokens_remaining` right after this movement (audit trail, not a source of truth).
  balance_after BIGINT NOT NULL CHECK (balance_after >= 0),
  created_at TIMESTAMPTZ NOT NULL DEFAULT now(),
  UNIQUE (user_id, idempotency_key),
  CHECK (movement_type NOT IN ('opening_balance', 'issuance', 'refund') OR amount_tokens > 0),
  CHECK (movement_type NOT IN ('revoke', 'expiry') OR amount_tokens < 0),
  -- Taking credits away or hand-correcting needs a stated reason.
  CHECK (movement_type NOT IN ('revoke', 'adjustment') OR reason IS NOT NULL),
  -- Store-driven credits point at the store transaction.
  CHECK (source <> 'apple' OR source_ref IS NOT NULL),
  CHECK (movement_type <> 'opening_balance' OR source = 'migration')
);

CREATE INDEX IF NOT EXISTS ai_credit_movements_user_created_idx
  ON public.ai_credit_movements (user_id, created_at DESC);
-- At most one opening balance per user.
CREATE UNIQUE INDEX IF NOT EXISTS ai_credit_movements_one_opening_idx
  ON public.ai_credit_movements (user_id) WHERE movement_type = 'opening_balance';

ALTER TABLE public.ai_credit_movements ENABLE ROW LEVEL SECURITY;
ALTER TABLE public.ai_credit_movements FORCE ROW LEVEL SECURITY;
-- No policy at all (like ai_credit_provider_attempts): clients cannot read or
-- write; reason / actor / source_ref are internal and clients read the balance
-- from `ai_credits`. service_role bypasses RLS. Append-only for the API role:
-- no UPDATE / DELETE grant.
-- Supabase's default privileges grant ALL to service_role, so append-only must
-- be revoked explicitly, not just "not granted".
REVOKE ALL ON TABLE public.ai_credit_movements FROM PUBLIC, anon, authenticated, service_role;
GRANT SELECT, INSERT ON TABLE public.ai_credit_movements TO service_role;

-- Σ movements − Σ settled charges for one user: what remaining + reserved must equal.
CREATE OR REPLACE FUNCTION public.ai_credit_expected_total(p_user_id UUID)
RETURNS BIGINT
LANGUAGE sql
STABLE
SECURITY DEFINER
SET search_path = public
AS $$
  SELECT COALESCE((SELECT sum(amount_tokens) FROM public.ai_credit_movements WHERE user_id = p_user_id), 0)
       - COALESCE((SELECT sum(charged_tokens) FROM public.ai_credit_reservations
                    WHERE user_id = p_user_id AND status = 'settled'), 0);
$$;

-- Status values:
--   posted     — movement recorded, balance changed (opening: recorded only)
--   duplicate  — same key, same content: nothing changed, original returned
--   conflict   — same key, other content: nothing changed
--   invalid    — arguments break a rule above
--   insufficient — a debit larger than tokens_remaining (holds are untouchable;
--                  what to do with refund-after-spend is an owner decision)
--   opening_mismatch — opening amount ≠ the unexplained balance, or the user
--                  already has movements
CREATE OR REPLACE FUNCTION public.post_ai_credit_movement(
  p_user_id UUID,
  p_movement_type TEXT,
  p_amount_tokens BIGINT,
  p_source TEXT,
  p_source_ref TEXT,
  p_reason TEXT,
  p_actor TEXT,
  p_idempotency_key TEXT
)
RETURNS TABLE (status TEXT, movement_id UUID, tokens_remaining BIGINT)
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = public
AS $$
DECLARE
  v_prev public.ai_credit_movements%ROWTYPE;
  v_remaining BIGINT;
  v_reserved BIGINT;
  v_after BIGINT;
  v_id UUID;
BEGIN
  IF p_user_id IS NULL OR p_idempotency_key IS NULL
     OR char_length(p_idempotency_key) NOT BETWEEN 16 AND 128
     OR p_movement_type IS NULL
     OR p_movement_type NOT IN ('opening_balance', 'issuance', 'refund', 'revoke', 'expiry', 'adjustment')
     OR p_source IS NULL OR p_source NOT IN ('apple', 'admin', 'system', 'migration')
     OR p_amount_tokens IS NULL OR p_amount_tokens = 0 OR abs(p_amount_tokens) > 1000000000
     OR (p_movement_type IN ('opening_balance', 'issuance', 'refund') AND p_amount_tokens < 0)
     OR (p_movement_type IN ('revoke', 'expiry') AND p_amount_tokens > 0)
     OR (p_movement_type IN ('revoke', 'adjustment') AND (p_reason IS NULL OR char_length(p_reason) NOT BETWEEN 1 AND 200))
     OR (p_reason IS NOT NULL AND char_length(p_reason) NOT BETWEEN 1 AND 200)
     OR (p_source_ref IS NOT NULL AND char_length(p_source_ref) NOT BETWEEN 1 AND 200)
     OR (p_actor IS NOT NULL AND char_length(p_actor) NOT BETWEEN 1 AND 100)
     OR (p_source = 'apple' AND p_source_ref IS NULL)
     OR (p_movement_type = 'opening_balance' AND p_source <> 'migration')
  THEN
    RETURN QUERY SELECT 'invalid'::TEXT, NULL::UUID, NULL::BIGINT;
    RETURN;
  END IF;

  -- Serialise every balance change of this user on the credits row (same lock
  -- reserve / settle / release take), then decide idempotency under it.
  INSERT INTO public.ai_credits (user_id, tokens_remaining, tokens_reserved)
  VALUES (p_user_id, 0, 0)
  ON CONFLICT (user_id) DO NOTHING;
  SELECT c.tokens_remaining, c.tokens_reserved INTO v_remaining, v_reserved
    FROM public.ai_credits c WHERE c.user_id = p_user_id FOR UPDATE;

  SELECT * INTO v_prev FROM public.ai_credit_movements m
   WHERE m.user_id = p_user_id AND m.idempotency_key = p_idempotency_key;
  IF FOUND THEN
    IF v_prev.movement_type = p_movement_type
       AND v_prev.amount_tokens = p_amount_tokens
       AND v_prev.source = p_source
       AND v_prev.source_ref IS NOT DISTINCT FROM p_source_ref THEN
      RETURN QUERY SELECT 'duplicate'::TEXT, v_prev.id, v_remaining;
    ELSE
      RETURN QUERY SELECT 'conflict'::TEXT, v_prev.id, v_remaining;
    END IF;
    RETURN;
  END IF;

  IF p_movement_type = 'opening_balance' THEN
    IF EXISTS (SELECT 1 FROM public.ai_credit_movements m WHERE m.user_id = p_user_id)
       OR p_amount_tokens <> v_remaining + v_reserved - public.ai_credit_expected_total(p_user_id) THEN
      RETURN QUERY SELECT 'opening_mismatch'::TEXT, NULL::UUID, v_remaining;
      RETURN;
    END IF;
    v_after := v_remaining;
  ELSE
    IF v_remaining + p_amount_tokens < 0 THEN
      RETURN QUERY SELECT 'insufficient'::TEXT, NULL::UUID, v_remaining;
      RETURN;
    END IF;
    v_after := v_remaining + p_amount_tokens;
    UPDATE public.ai_credits c
       SET tokens_remaining = v_after, updated_at = now()
     WHERE c.user_id = p_user_id;
  END IF;

  INSERT INTO public.ai_credit_movements (
    user_id, movement_type, amount_tokens, source, source_ref, reason, actor,
    idempotency_key, balance_after
  ) VALUES (
    p_user_id, p_movement_type, p_amount_tokens, p_source, p_source_ref, p_reason, p_actor,
    p_idempotency_key, v_after
  ) RETURNING id INTO v_id;

  RETURN QUERY SELECT 'posted'::TEXT, v_id, v_after;
END;
$$;

-- Users whose balance is not explained by movements and settled charges.
-- `needs_opening` = no movement at all yet (legacy balance → PR D backfill).
CREATE OR REPLACE FUNCTION public.ai_credit_invariant_report(p_limit INTEGER DEFAULT 100)
RETURNS TABLE (
  user_id UUID,
  tokens_remaining BIGINT,
  tokens_reserved BIGINT,
  expected_total BIGINT,
  difference BIGINT,
  needs_opening BOOLEAN
)
LANGUAGE sql
STABLE
SECURITY DEFINER
SET search_path = public
AS $$
  SELECT c.user_id, c.tokens_remaining, c.tokens_reserved, e.total,
         c.tokens_remaining + c.tokens_reserved - e.total,
         NOT EXISTS (SELECT 1 FROM public.ai_credit_movements m WHERE m.user_id = c.user_id)
    FROM public.ai_credits c
   CROSS JOIN LATERAL (SELECT public.ai_credit_expected_total(c.user_id) AS total) e
   WHERE c.tokens_remaining + c.tokens_reserved <> e.total
   ORDER BY c.user_id
   LIMIT GREATEST(LEAST(COALESCE(p_limit, 100), 1000), 1);
$$;

REVOKE ALL ON FUNCTION public.ai_credit_expected_total(UUID) FROM PUBLIC, anon, authenticated;
REVOKE ALL ON FUNCTION public.post_ai_credit_movement(UUID, TEXT, BIGINT, TEXT, TEXT, TEXT, TEXT, TEXT)
  FROM PUBLIC, anon, authenticated;
REVOKE ALL ON FUNCTION public.ai_credit_invariant_report(INTEGER) FROM PUBLIC, anon, authenticated;
GRANT EXECUTE ON FUNCTION public.ai_credit_expected_total(UUID) TO service_role;
GRANT EXECUTE ON FUNCTION public.post_ai_credit_movement(UUID, TEXT, BIGINT, TEXT, TEXT, TEXT, TEXT, TEXT)
  TO service_role;
GRANT EXECUTE ON FUNCTION public.ai_credit_invariant_report(INTEGER) TO service_role;
