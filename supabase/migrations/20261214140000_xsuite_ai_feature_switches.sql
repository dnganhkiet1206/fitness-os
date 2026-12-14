-- ════════════════════════════════════════════════════════════════════════════
-- AI feature switches: an admin can pause one AI feature without a deploy.
--
-- `ai_feature_switches` holds one row per AI kind that an admin has touched;
-- no row means "on". `ai_feature_paused(kind)` (service_role only) is asked by
-- the Edge Function gate (`_shared/guard.ts`, `aiGate`) before it reserves
-- anything: a paused feature answers 503 `feature_paused`, spends no quota and
-- never reaches the AI provider. Admins read and change the switches through
-- `admin_ai_switches()` / `admin_set_ai_switch()` behind
-- `moderation_require(true)`; pausing needs a reason, and every change is
-- written to `moderation_audit_log` (SET_AI_SWITCH, target_type feature).
-- If the switch table cannot be read the gate stays open: this is a safety
-- valve, not a billing control (quota and credits are enforced elsewhere).
--
-- Công tắc tắt tạm từng tính năng AI (Kiệt 14/12/2026, mục 4). Admin tắt / bật
-- trong app, không cần deploy. Tắt thì hàm trả 503 `feature_paused`, không tốn
-- lượt, không gọi nhà cung cấp. Tắt bắt buộc có lý do; mỗi lần đổi ghi nhật ký.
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
  'REFUND_AI_CALL',
  'SET_AI_SWITCH'));

ALTER TABLE public.moderation_audit_log DROP CONSTRAINT moderation_audit_log_target_type_check;
ALTER TABLE public.moderation_audit_log ADD CONSTRAINT moderation_audit_log_target_type_check
  CHECK (target_type IN ('post', 'comment', 'appeal', 'image', 'user', 'feedback', 'reservation', 'feature'));


/* ── 2. bảng công tắc ── */
CREATE TABLE public.ai_feature_switches (
  kind text PRIMARY KEY CHECK (kind IN (
    'ai-coach', 'ai-coach-memory', 'ai-log-parse', 'ai-meal-suggest',
    'ai-smart-nudges', 'ai-weekly-review', 'body-check', 'scan-food')),
  enabled boolean NOT NULL DEFAULT true,
  reason text CHECK (reason IS NULL OR char_length(reason) BETWEEN 3 AND 200),
  updated_by uuid REFERENCES auth.users(id) ON DELETE SET NULL,
  updated_at timestamptz NOT NULL DEFAULT now(),
  CHECK (enabled OR reason IS NOT NULL)
);
CREATE INDEX ai_feature_switches_updated_by_idx ON public.ai_feature_switches (updated_by);
ALTER TABLE public.ai_feature_switches ENABLE ROW LEVEL SECURITY;
ALTER TABLE public.ai_feature_switches FORCE ROW LEVEL SECURITY;
REVOKE ALL ON public.ai_feature_switches FROM PUBLIC, anon, authenticated, service_role;
GRANT SELECT ON public.ai_feature_switches TO service_role;


/* ── 3. cổng hỏi (chỉ service_role — Edge Function) ── */
CREATE OR REPLACE FUNCTION public.ai_feature_paused(p_kind text)
RETURNS boolean
LANGUAGE sql
STABLE
SECURITY DEFINER
SET search_path = public
AS $$
  SELECT EXISTS (SELECT 1 FROM public.ai_feature_switches WHERE kind = p_kind AND NOT enabled)
$$;
REVOKE ALL ON FUNCTION public.ai_feature_paused(text) FROM PUBLIC, anon, authenticated;
GRANT EXECUTE ON FUNCTION public.ai_feature_paused(text) TO service_role;


/* ── 4. admin đọc công tắc (đủ 8 loại, loại chưa chạm = bật) ── */
CREATE OR REPLACE FUNCTION public.admin_ai_switches()
RETURNS jsonb
LANGUAGE plpgsql
STABLE
SECURITY DEFINER
SET search_path = public
AS $$
DECLARE
  v_actor uuid := public.moderation_require(true);
BEGIN
  RETURN (
    SELECT jsonb_agg(jsonb_build_object(
             'kind', k.kind,
             'enabled', coalesce(s.enabled, true),
             'reason', s.reason,
             'updated_at', s.updated_at) ORDER BY k.kind)
      FROM unnest(ARRAY['ai-coach', 'ai-coach-memory', 'ai-log-parse', 'ai-meal-suggest',
                        'ai-smart-nudges', 'ai-weekly-review', 'body-check', 'scan-food']) AS k(kind)
      LEFT JOIN ai_feature_switches s ON s.kind = k.kind);
END;
$$;
REVOKE EXECUTE ON FUNCTION public.admin_ai_switches() FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.admin_ai_switches() TO authenticated;


/* ── 5. admin bật / tắt ── */
-- Không đổi gì thì không ghi nhật ký. Tắt cần lý do 3–200 ký tự; bật thì lý do
-- tuỳ chọn (lý do cũ bị xoá).
CREATE OR REPLACE FUNCTION public.admin_set_ai_switch(p_kind text, p_enabled boolean, p_reason text DEFAULT NULL)
RETURNS jsonb
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = public
AS $$
DECLARE
  v_actor uuid := public.moderation_require(true);
  v_reason text := nullif(btrim(coalesce(p_reason, '')), '');
  v_was boolean;
BEGIN
  IF p_kind IS NULL OR p_kind NOT IN ('ai-coach', 'ai-coach-memory', 'ai-log-parse', 'ai-meal-suggest',
                                      'ai-smart-nudges', 'ai-weekly-review', 'body-check', 'scan-food') THEN
    RAISE EXCEPTION 'invalid kind' USING ERRCODE = '22023';
  END IF;
  IF p_enabled IS NULL THEN
    RAISE EXCEPTION 'invalid state' USING ERRCODE = '22023';
  END IF;
  IF NOT p_enabled AND (v_reason IS NULL OR char_length(v_reason) NOT BETWEEN 3 AND 200) THEN
    RAISE EXCEPTION 'reason must be 3 to 200 characters' USING ERRCODE = '22023';
  END IF;
  IF v_reason IS NOT NULL AND char_length(v_reason) > 200 THEN
    RAISE EXCEPTION 'reason must be 3 to 200 characters' USING ERRCODE = '22023';
  END IF;

  SELECT enabled INTO v_was FROM ai_feature_switches WHERE kind = p_kind FOR UPDATE;
  IF coalesce(v_was, true) IS DISTINCT FROM p_enabled THEN
    INSERT INTO ai_feature_switches (kind, enabled, reason, updated_by, updated_at)
    VALUES (p_kind, p_enabled, CASE WHEN p_enabled THEN NULL ELSE v_reason END, v_actor, now())
    ON CONFLICT (kind) DO UPDATE
      SET enabled = EXCLUDED.enabled, reason = EXCLUDED.reason,
          updated_by = EXCLUDED.updated_by, updated_at = EXCLUDED.updated_at;
    PERFORM public.moderation_log(v_actor, 'SET_AI_SWITCH', 'feature',
      md5('ai-feature:' || p_kind)::uuid, coalesce(v_reason, ''),
      jsonb_build_object('kind', p_kind, 'enabled', p_enabled));
  END IF;

  RETURN public.admin_ai_switches();
END;
$$;
REVOKE EXECUTE ON FUNCTION public.admin_set_ai_switch(text, boolean, text) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.admin_set_ai_switch(text, boolean, text) TO authenticated;
