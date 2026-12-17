-- ════════════════════════════════════════════════════════════════════════════
-- Admin reset of one account's AI call allowance for today.
--
-- `admin_reset_ai_usage(p_user, p_kind, p_reason)` (SECURITY DEFINER, behind
-- `moderation_require(true)`, admins only) sets today's `ai_usage.calls` of one
-- account back to 0: every AI feature when `p_kind` is NULL, one feature
-- otherwise. "Today" is the server's UTC day, the same day
-- `reserve_ai_operation` counts against, so a device clock never matters.
-- Only the free call allowance is reset: token balances, reservations, the
-- credit ledger and the token columns of `ai_usage` are not touched (a paid
-- call is given back one at a time with `admin_refund_ai_call`).
-- Nothing is deleted: every reset writes the count it replaced to
-- `ai_admin_usage_resets` and to `moderation_audit_log` (RESET_AI_USAGE,
-- target_type user). A reason is required, and an admin can reset at most 20
-- times per 24 hours. Free scan-food / body-check are limited per week: a reset
-- gives back today's calls of that week only.
--
-- Admin reset lượt AI hôm nay của một tài khoản (Kiệt 16/12/2026). Đưa số lần
-- gọi hôm nay (UTC, đúng ngày máy chủ đếm) về 0 cho mọi tính năng hoặc một tính
-- năng. Không đụng token đã mua, giữ chỗ hay sổ lượt. Không xoá gì: số cũ ghi
-- vào sổ reset và nhật ký kiểm duyệt. Bắt buộc có lý do, mỗi admin tối đa 20
-- lần / 24 giờ.
-- ════════════════════════════════════════════════════════════════════════════

/* ── 1. nhật ký: thêm hành động ── */
ALTER TABLE public.moderation_audit_log DROP CONSTRAINT moderation_audit_log_action_check;
ALTER TABLE public.moderation_audit_log ADD CONSTRAINT moderation_audit_log_action_check CHECK (action IN (
  'HIDE_POST', 'RESTORE_POST', 'REMOVE_POST',
  'HIDE_COMMENT', 'RESTORE_COMMENT', 'REMOVE_COMMENT',
  'DISMISS_REPORT', 'APPROVE_APPEAL', 'REJECT_APPEAL',
  'ADD_IMAGE', 'REMOVE_IMAGE', 'RESTORE_IMAGE', 'ROLE_CHANGE',
  'RESTRICT_USER', 'UNRESTRICT_USER',
  'FEEDBACK_UPDATE',
  'REFUND_AI_CALL',
  'SET_AI_SWITCH',
  'RESET_AI_USAGE'));


/* ── 2. sổ reset: một dòng cho mỗi tính năng đã reset ── */
-- Server-only, like the other credit tables: RLS forced, no policy, only the
-- RPC below writes it. Never deleted except with the account (cascade).
CREATE TABLE public.ai_admin_usage_resets (
  id uuid PRIMARY KEY DEFAULT gen_random_uuid(),
  -- One id per admin action: resetting every feature writes several rows with
  -- the same batch, and the 20-per-24-hours limit counts batches.
  batch_id uuid NOT NULL,
  user_id uuid NOT NULL REFERENCES auth.users(id) ON DELETE CASCADE,
  actor_id uuid REFERENCES auth.users(id) ON DELETE SET NULL,
  day date NOT NULL,
  kind text NOT NULL,
  calls_before integer NOT NULL CHECK (calls_before > 0),
  reason text NOT NULL CHECK (char_length(reason) BETWEEN 3 AND 200),
  created_at timestamptz NOT NULL DEFAULT now()
);
CREATE INDEX ai_admin_usage_resets_user_idx ON public.ai_admin_usage_resets (user_id, day);
CREATE INDEX ai_admin_usage_resets_actor_idx ON public.ai_admin_usage_resets (actor_id, created_at, batch_id);
ALTER TABLE public.ai_admin_usage_resets ENABLE ROW LEVEL SECURITY;
ALTER TABLE public.ai_admin_usage_resets FORCE ROW LEVEL SECURITY;
REVOKE ALL ON public.ai_admin_usage_resets FROM PUBLIC, anon, authenticated, service_role;
GRANT SELECT ON public.ai_admin_usage_resets TO service_role;


/* ── 3. reset lượt hôm nay ── */
CREATE OR REPLACE FUNCTION public.admin_reset_ai_usage(p_user uuid, p_kind text, p_reason text)
RETURNS jsonb
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = public
AS $$
DECLARE
  v_actor uuid := public.moderation_require(true);
  v_reason text := btrim(coalesce(p_reason, ''));
  v_kind text := nullif(btrim(coalesce(p_kind, '')), '');
  v_today date := (now() AT TIME ZONE 'utc')::date;
  v_calls bigint := 0;
  v_kinds jsonb := '[]'::jsonb;
  v_batch uuid := gen_random_uuid();
  u record;
BEGIN
  IF char_length(v_reason) NOT BETWEEN 3 AND 200 THEN
    RAISE EXCEPTION 'reason must be 3 to 200 characters' USING ERRCODE = '22023';
  END IF;
  IF v_kind IS NOT NULL AND v_kind !~ '^[a-z][a-z-]{1,39}$' THEN
    RAISE EXCEPTION 'invalid kind' USING ERRCODE = '22023';
  END IF;
  IF NOT EXISTS (SELECT 1 FROM auth.users WHERE id = p_user) THEN
    RAISE EXCEPTION 'user not found' USING ERRCODE = 'P0002';
  END IF;

  -- Same per-user lock `reserve_ai_operation` takes, so a reset never races a
  -- new call of that user over the same `ai_usage` row.
  PERFORM pg_advisory_xact_lock(hashtextextended(p_user::text, 0));

  IF (SELECT count(DISTINCT batch_id) FROM ai_admin_usage_resets
       WHERE actor_id = v_actor AND created_at > now() - interval '24 hours') >= 20 THEN
    RAISE EXCEPTION 'reset limit reached (20 per 24 hours)' USING ERRCODE = '54000';
  END IF;

  FOR u IN
    SELECT kind, calls FROM ai_usage
     WHERE user_id = p_user AND day = v_today AND calls > 0
       AND (v_kind IS NULL OR kind = v_kind)
     ORDER BY kind
     FOR UPDATE
  LOOP
    INSERT INTO ai_admin_usage_resets (batch_id, user_id, actor_id, day, kind, calls_before, reason)
    VALUES (v_batch, p_user, v_actor, v_today, u.kind, u.calls, v_reason);
    UPDATE ai_usage SET calls = 0 WHERE user_id = p_user AND day = v_today AND kind = u.kind;
    v_calls := v_calls + u.calls;
    v_kinds := v_kinds || jsonb_build_object('kind', u.kind, 'calls_before', u.calls);
  END LOOP;

  IF v_calls = 0 THEN
    RETURN jsonb_build_object('status', 'nothing_to_reset', 'day', v_today, 'calls_reset', 0, 'kinds', v_kinds);
  END IF;

  PERFORM public.moderation_log(v_actor, 'RESET_AI_USAGE', 'user', p_user, v_reason,
    jsonb_build_object('day', v_today, 'kind', v_kind, 'calls_reset', v_calls, 'kinds', v_kinds));

  RETURN jsonb_build_object('status', 'reset', 'day', v_today, 'calls_reset', v_calls, 'kinds', v_kinds);
END;
$$;
REVOKE EXECUTE ON FUNCTION public.admin_reset_ai_usage(uuid, text, text) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.admin_reset_ai_usage(uuid, text, text) TO authenticated;
