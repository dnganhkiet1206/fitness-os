-- ════════════════════════════════════════════════════════════════════════════
-- Admin operations: account support view, AI call refunds and a health board.
--
-- Three SECURITY DEFINER RPCs behind `moderation_require(true)` (admins only,
-- the same gate as every `admin_*` function):
--   * `admin_user_ai(p_user)`: one account's plan, AI credit balance, AI usage
--     of the last 7 days and its 30 most recent AI operations. No health data
--     (meals, weight, workouts, photos, sleep) is ever returned.
--   * `admin_refund_ai_call(p_reservation, p_reason)`: gives back ONE AI call
--     that completed badly or whose outcome is unknown (`settled` /
--     `uncertain`; a `released` call was already given back automatically). It lowers that day's `ai_usage.calls` by one
--     and, for a settled paid (overage) call of an account whose balance is
--     already explained by the credit ledger, posts a `refund` movement through
--     `post_ai_credit_movement`. At most once per operation (primary key of
--     `ai_admin_refunds`), at most 20 refunds per admin per 24 hours, reason
--     required, written to `moderation_audit_log` (REFUND_AI_CALL).
--   * `admin_ops_health()`: read-only counters: users, today's AI calls and
--     failures per feature, uncertain / stuck operations, credit-ledger
--     mismatches, new feedback, recent refunds.
-- Nothing here deletes data, changes a plan, or touches another user's health
-- records.
--
-- Vận hành cho admin (Kiệt 14/12/2026: "làm lần lượt" mục 1–3). Ba RPC chỉ admin
-- gọi được. Tra cứu tài khoản: gói, số dư lượt AI, dùng AI 7 ngày, 30 lần gọi AI
-- gần nhất — KHÔNG trả dữ liệu sức khoẻ. Hoàn một lượt AI: trả lại một lượt của
-- ngày gọi, và nếu là lượt trả phí đã tính tiền thì hoàn token qua sổ lượt; mỗi
-- lần gọi hoàn tối đa một lần, mỗi admin tối đa 20 lần / 24 giờ, bắt buộc có lý
-- do, ghi nhật ký kiểm duyệt. Bảng tình trạng: chỉ đọc. Không xoá gì, không đổi
-- gói.
-- ════════════════════════════════════════════════════════════════════════════

/* ── 1. nhật ký: thêm hành động và loại đích ── */
ALTER TABLE public.moderation_audit_log DROP CONSTRAINT moderation_audit_log_action_check;
ALTER TABLE public.moderation_audit_log ADD CONSTRAINT moderation_audit_log_action_check CHECK (action IN (
  'HIDE_POST', 'RESTORE_POST', 'REMOVE_POST',
  'HIDE_COMMENT', 'RESTORE_COMMENT', 'REMOVE_COMMENT',
  'DISMISS_REPORT', 'APPROVE_APPEAL', 'REJECT_APPEAL',
  'ADD_IMAGE', 'REMOVE_IMAGE', 'RESTORE_IMAGE', 'ROLE_CHANGE',
  'RESTRICT_USER', 'UNRESTRICT_USER',
  'FEEDBACK_UPDATE',
  'REFUND_AI_CALL'));

ALTER TABLE public.moderation_audit_log DROP CONSTRAINT moderation_audit_log_target_type_check;
ALTER TABLE public.moderation_audit_log ADD CONSTRAINT moderation_audit_log_target_type_check
  CHECK (target_type IN ('post', 'comment', 'appeal', 'image', 'user', 'feedback', 'reservation'));


/* ── 2. sổ hoàn lượt: một dòng cho mỗi lần gọi AI đã hoàn ── */
-- Server-only, like the other credit tables: RLS forced, no policy, only the
-- RPC below writes it. Never deleted except with the account (cascade).
CREATE TABLE public.ai_admin_refunds (
  reservation_id uuid PRIMARY KEY REFERENCES public.ai_credit_reservations(id) ON DELETE CASCADE,
  user_id uuid NOT NULL REFERENCES auth.users(id) ON DELETE CASCADE,
  actor_id uuid REFERENCES auth.users(id) ON DELETE SET NULL,
  reason text NOT NULL CHECK (char_length(reason) BETWEEN 3 AND 200),
  calls_refunded integer NOT NULL CHECK (calls_refunded IN (0, 1)),
  tokens_refunded bigint NOT NULL DEFAULT 0 CHECK (tokens_refunded >= 0),
  movement_id uuid REFERENCES public.ai_credit_movements(id) ON DELETE SET NULL,
  created_at timestamptz NOT NULL DEFAULT now()
);
CREATE INDEX ai_admin_refunds_user_idx ON public.ai_admin_refunds (user_id);
CREATE INDEX ai_admin_refunds_actor_idx ON public.ai_admin_refunds (actor_id, created_at);
CREATE INDEX ai_admin_refunds_movement_idx ON public.ai_admin_refunds (movement_id);
ALTER TABLE public.ai_admin_refunds ENABLE ROW LEVEL SECURITY;
ALTER TABLE public.ai_admin_refunds FORCE ROW LEVEL SECURITY;
REVOKE ALL ON public.ai_admin_refunds FROM PUBLIC, anon, authenticated, service_role;
GRANT SELECT ON public.ai_admin_refunds TO service_role;


/* ── 3. tra cứu một tài khoản (gói, lượt AI, các lần gọi AI gần đây) ── */
CREATE OR REPLACE FUNCTION public.admin_user_ai(p_user uuid)
RETURNS jsonb
LANGUAGE plpgsql
STABLE
SECURITY DEFINER
SET search_path = public
AS $$
DECLARE
  v_actor uuid := public.moderation_require(true);
  v_user jsonb;
BEGIN
  SELECT to_jsonb(u) INTO v_user FROM auth.users u WHERE u.id = p_user;
  IF v_user IS NULL THEN
    RAISE EXCEPTION 'user not found' USING ERRCODE = 'P0002';
  END IF;

  RETURN jsonb_build_object(
    'user_id', p_user,
    'email', v_user->>'email',
    'created_at', v_user->>'created_at',
    'last_sign_in_at', v_user->>'last_sign_in_at',
    'plan', (SELECT jsonb_build_object('tier', e.tier, 'store', e.store, 'expires_at', e.expires_at)
               FROM entitlements e WHERE e.user_id = p_user),
    'credits', jsonb_build_object(
      'remaining', coalesce((SELECT c.tokens_remaining FROM ai_credits c WHERE c.user_id = p_user), 0),
      'reserved', coalesce((SELECT c.tokens_reserved FROM ai_credits c WHERE c.user_id = p_user), 0),
      'ledger', EXISTS (SELECT 1 FROM ai_credit_movements m WHERE m.user_id = p_user)),
    'usage', coalesce((
      SELECT jsonb_agg(jsonb_build_object('day', u.day, 'kind', u.kind, 'calls', u.calls)
                       ORDER BY u.day DESC, u.kind)
        FROM ai_usage u
       WHERE u.user_id = p_user AND u.day > (now() AT TIME ZONE 'utc')::date - 7), '[]'::jsonb),
    'operations', coalesce((
      SELECT jsonb_agg(jsonb_build_object(
               'id', r.id, 'kind', r.kind, 'gate', r.gate, 'status', r.status,
               'error_code', r.error_code, 'charged_tokens', r.charged_tokens,
               'created_at', r.created_at,
               'refunded', EXISTS (SELECT 1 FROM ai_admin_refunds f WHERE f.reservation_id = r.id))
             ORDER BY r.created_at DESC, r.id DESC)
        FROM (SELECT * FROM ai_credit_reservations
               WHERE user_id = p_user
               ORDER BY created_at DESC, id DESC
               LIMIT 30) r), '[]'::jsonb));
END;
$$;
REVOKE EXECUTE ON FUNCTION public.admin_user_ai(uuid) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.admin_user_ai(uuid) TO authenticated;


/* ── 4. hoàn một lượt AI ── */
CREATE OR REPLACE FUNCTION public.admin_refund_ai_call(p_reservation uuid, p_reason text)
RETURNS jsonb
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = public
AS $$
DECLARE
  v_actor uuid := public.moderation_require(true);
  v_reason text := btrim(coalesce(p_reason, ''));
  v_user uuid;
  r public.ai_credit_reservations%ROWTYPE;
  v_prev public.ai_admin_refunds%ROWTYPE;
  v_calls integer := 0;
  v_tokens bigint := 0;
  v_movement uuid;
  v_skipped boolean := false;
  m record;
BEGIN
  IF char_length(v_reason) NOT BETWEEN 3 AND 200 THEN
    RAISE EXCEPTION 'reason must be 3 to 200 characters' USING ERRCODE = '22023';
  END IF;

  SELECT user_id INTO v_user FROM ai_credit_reservations WHERE id = p_reservation;
  IF v_user IS NULL THEN
    RAISE EXCEPTION 'operation not found' USING ERRCODE = 'P0002';
  END IF;
  -- Same per-user lock `reserve_ai_operation` takes, so a refund never races a
  -- new call of that user over the same `ai_usage` row.
  PERFORM pg_advisory_xact_lock(hashtextextended(v_user::text, 0));
  SELECT * INTO r FROM ai_credit_reservations WHERE id = p_reservation FOR UPDATE;

  SELECT * INTO v_prev FROM ai_admin_refunds WHERE reservation_id = p_reservation;
  IF FOUND THEN
    RETURN jsonb_build_object('status', 'already_refunded',
      'calls_refunded', v_prev.calls_refunded, 'tokens_refunded', v_prev.tokens_refunded,
      'tokens_skipped', false);
  END IF;

  IF r.status = 'reserved' THEN
    RAISE EXCEPTION 'operation still running' USING ERRCODE = '55000';
  END IF;
  -- A known failure was already given back by `release_ai_operation` (call
  -- count and held tokens); refunding it again would pay twice.
  IF r.status = 'released' THEN
    RAISE EXCEPTION 'operation already given back when it failed' USING ERRCODE = '55000';
  END IF;

  IF (SELECT count(*) FROM ai_admin_refunds
       WHERE actor_id = v_actor AND created_at > now() - interval '24 hours') >= 20 THEN
    RAISE EXCEPTION 'refund limit reached (20 per 24 hours)' USING ERRCODE = '54000';
  END IF;

  UPDATE ai_usage SET calls = calls - 1
   WHERE user_id = r.user_id AND kind = r.kind
     AND day = (r.created_at AT TIME ZONE 'utc')::date
     AND calls > 0;
  GET DIAGNOSTICS v_calls = ROW_COUNT;

  -- Paid tokens only come back through the credit ledger. An account with a
  -- balance the ledger does not explain yet (no movement at all) is left for
  -- the opening-balance backfill: posting a refund first would make that
  -- backfill impossible, so the call count is refunded and the tokens are not.
  IF r.status = 'settled' AND r.charged_tokens > 0 THEN
    IF EXISTS (SELECT 1 FROM ai_credit_movements WHERE user_id = r.user_id) THEN
      SELECT * INTO m FROM public.post_ai_credit_movement(
        r.user_id, 'refund', r.charged_tokens, 'admin', r.id::text, v_reason, v_actor::text,
        'admin-refund:' || r.id::text);
      IF m.status IN ('posted', 'duplicate') THEN
        v_tokens := r.charged_tokens;
        v_movement := m.movement_id;
      ELSE
        RAISE EXCEPTION 'credit refund failed: %', m.status USING ERRCODE = '55000';
      END IF;
    ELSE
      v_skipped := true;
    END IF;
  END IF;

  INSERT INTO ai_admin_refunds (reservation_id, user_id, actor_id, reason, calls_refunded, tokens_refunded, movement_id)
  VALUES (r.id, r.user_id, v_actor, v_reason, v_calls, v_tokens, v_movement);

  PERFORM public.moderation_log(v_actor, 'REFUND_AI_CALL', 'reservation', r.id, v_reason,
    jsonb_build_object('user_id', r.user_id, 'kind', r.kind, 'status', r.status,
                       'calls', v_calls, 'tokens', v_tokens, 'tokens_skipped', v_skipped));

  RETURN jsonb_build_object('status', 'refunded', 'calls_refunded', v_calls,
    'tokens_refunded', v_tokens, 'tokens_skipped', v_skipped);
END;
$$;
REVOKE EXECUTE ON FUNCTION public.admin_refund_ai_call(uuid, text) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.admin_refund_ai_call(uuid, text) TO authenticated;


/* ── 5. bảng tình trạng (chỉ đọc) ── */
CREATE OR REPLACE FUNCTION public.admin_ops_health()
RETURNS jsonb
LANGUAGE plpgsql
STABLE
SECURITY DEFINER
SET search_path = public
AS $$
DECLARE
  v_actor uuid := public.moderation_require(true);
  v_today date := (now() AT TIME ZONE 'utc')::date;
BEGIN
  RETURN jsonb_build_object(
    'generated_at', now(),
    'users', jsonb_build_object(
      'total', (SELECT count(*) FROM auth.users),
      'new_7d', (SELECT count(*) FROM auth.users u WHERE (to_jsonb(u)->>'created_at')::timestamptz > now() - interval '7 days'),
      'ai_active_7d', (SELECT count(DISTINCT user_id) FROM ai_usage WHERE day > v_today - 7)),
    'ai_today', coalesce((
      SELECT jsonb_agg(t.j ORDER BY t.kind)
        FROM (SELECT k.kind, jsonb_build_object(
                       'kind', k.kind,
                       'calls', coalesce((SELECT sum(u.calls) FROM ai_usage u
                                           WHERE u.day = v_today AND u.kind = k.kind), 0),
                       'settled', count(r.id) FILTER (WHERE r.status = 'settled'),
                       'released', count(r.id) FILTER (WHERE r.status = 'released'),
                       'uncertain', count(r.id) FILTER (WHERE r.status = 'uncertain'),
                       'errors', count(r.id) FILTER (WHERE r.error_code IS NOT NULL)) AS j
                FROM (SELECT DISTINCT kind FROM ai_usage WHERE day = v_today
                      UNION SELECT DISTINCT kind FROM ai_credit_reservations
                             WHERE created_at >= v_today::timestamp AT TIME ZONE 'utc') k
                LEFT JOIN ai_credit_reservations r
                  ON r.kind = k.kind AND r.created_at >= v_today::timestamp AT TIME ZONE 'utc'
               GROUP BY k.kind) t), '[]'::jsonb),
    'uncertain_open', (SELECT count(*) FROM ai_credit_reservations WHERE status = 'uncertain'),
    'stuck_reserved', (SELECT count(*) FROM ai_credit_reservations WHERE status = 'reserved' AND expires_at < now()),
    'ledger_mismatch', (SELECT count(*) FROM public.ai_credit_invariant_report(1000)),
    'feedback_new', (SELECT count(*) FROM app_feedback WHERE status = 'new'),
    'refunds_7d', (SELECT count(*) FROM ai_admin_refunds WHERE created_at > now() - interval '7 days'));
END;
$$;
REVOKE EXECUTE ON FUNCTION public.admin_ops_health() FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.admin_ops_health() TO authenticated;
