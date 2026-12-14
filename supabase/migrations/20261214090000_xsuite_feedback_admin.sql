-- ════════════════════════════════════════════════════════════════════════════
-- Feedback inbox for admins (in-app feedback, slice 2).
--
-- Admins read every report, change its status and keep a private note, through
-- two SECURITY DEFINER RPCs gated by `moderation_require(true)`, the same gate as
-- the existing `admin_*` functions. Every change is written to the append-only
-- `moderation_audit_log` (action FEEDBACK_UPDATE, target_type feedback); the note
-- text itself is not copied there. Admins may also read the private `feedback`
-- bucket so the app can create a short-lived signed URL for a screenshot.
-- Ordinary users gain nothing: they still only insert and read their own rows
-- (20261213090000_app_feedback.sql), and nobody can delete a report.
--
-- Hộp thư góp ý cho admin (Lát 2, Kiệt duyệt mock 14/12/2026). Admin đọc mọi góp
-- ý, đổi trạng thái, ghi chú riêng — chỉ qua hai RPC dưới, cùng cửa
-- `moderation_require(true)` với các hàm `admin_*`. Mỗi lần đổi ghi vào nhật ký
-- kiểm duyệt (không chép nội dung ghi chú). Admin đọc được bucket `feedback` để
-- app tạo link ký tạm xem ảnh. Người thường không được thêm quyền gì.
-- ════════════════════════════════════════════════════════════════════════════

/* ── 1. nhật ký: thêm hành động và loại đích ── */
ALTER TABLE public.moderation_audit_log DROP CONSTRAINT moderation_audit_log_action_check;
ALTER TABLE public.moderation_audit_log ADD CONSTRAINT moderation_audit_log_action_check CHECK (action IN (
  'HIDE_POST', 'RESTORE_POST', 'REMOVE_POST',
  'HIDE_COMMENT', 'RESTORE_COMMENT', 'REMOVE_COMMENT',
  'DISMISS_REPORT', 'APPROVE_APPEAL', 'REJECT_APPEAL',
  'ADD_IMAGE', 'REMOVE_IMAGE', 'RESTORE_IMAGE', 'ROLE_CHANGE',
  'RESTRICT_USER', 'UNRESTRICT_USER',
  'FEEDBACK_UPDATE'));

ALTER TABLE public.moderation_audit_log DROP CONSTRAINT moderation_audit_log_target_type_check;
ALTER TABLE public.moderation_audit_log ADD CONSTRAINT moderation_audit_log_target_type_check
  CHECK (target_type IN ('post', 'comment', 'appeal', 'image', 'user', 'feedback'));


/* ── 2. một dòng góp ý dạng JSON (dùng chung cho hai RPC) ── */
CREATE OR REPLACE FUNCTION public.feedback_row_json(f public.app_feedback)
RETURNS jsonb
LANGUAGE sql
IMMUTABLE
SET search_path = public
AS $$
  SELECT jsonb_build_object(
    'id', f.id, 'user_id', f.user_id, 'kind', f.kind, 'message', f.message,
    'screen', f.screen, 'metric', f.metric, 'shown_value', f.shown_value,
    'expected_value', f.expected_value, 'screenshot_path', f.screenshot_path,
    'app_version', f.app_version, 'os', f.os, 'device', f.device, 'locale', f.locale,
    'status', f.status, 'admin_note', f.admin_note,
    'created_at', f.created_at, 'updated_at', f.updated_at)
$$;
REVOKE EXECUTE ON FUNCTION public.feedback_row_json(public.app_feedback) FROM PUBLIC, anon, authenticated;


/* ── 3. danh sách + số đếm ── */
-- Mới nhất trước; trang sau bắt đầu dưới (p_before, p_before_id) của dòng cuối
-- trang trước. p_limit = 0: chỉ số đếm (huy hiệu "7 new" ở Cài đặt).
CREATE OR REPLACE FUNCTION public.admin_feedback_list(
  p_status text DEFAULT 'new',
  p_kind text DEFAULT NULL,
  p_before timestamptz DEFAULT NULL,
  p_before_id uuid DEFAULT NULL,
  p_limit integer DEFAULT 50)
RETURNS jsonb
LANGUAGE plpgsql
STABLE
SECURITY DEFINER
SET search_path = public
AS $$
DECLARE
  v_actor uuid := public.moderation_require(true);
  v_limit integer := greatest(0, least(coalesce(p_limit, 50), 100));
BEGIN
  IF p_status IS NULL OR p_status NOT IN ('new', 'in_progress', 'done', 'wontfix') THEN
    RAISE EXCEPTION 'invalid status' USING ERRCODE = '22023';
  END IF;
  IF p_kind IS NOT NULL AND p_kind NOT IN ('problem', 'idea', 'metric') THEN
    RAISE EXCEPTION 'invalid kind' USING ERRCODE = '22023';
  END IF;
  IF (p_before IS NULL) <> (p_before_id IS NULL) THEN
    RAISE EXCEPTION 'cursor needs both p_before and p_before_id' USING ERRCODE = '22023';
  END IF;

  RETURN jsonb_build_object(
    'counts', (
      SELECT jsonb_build_object(
        'new', count(*) FILTER (WHERE status = 'new'),
        'in_progress', count(*) FILTER (WHERE status = 'in_progress'),
        'done', count(*) FILTER (WHERE status = 'done'),
        'wontfix', count(*) FILTER (WHERE status = 'wontfix'))
      FROM app_feedback),
    'items', coalesce((
      SELECT jsonb_agg(public.feedback_row_json(f) ORDER BY f.created_at DESC, f.id DESC)
      FROM (
        SELECT * FROM app_feedback
         WHERE status = p_status
           AND (p_kind IS NULL OR kind = p_kind)
           AND (p_before IS NULL OR (created_at, id) < (p_before, p_before_id))
         ORDER BY created_at DESC, id DESC
         LIMIT v_limit) f), '[]'::jsonb));
END;
$$;
REVOKE EXECUTE ON FUNCTION public.admin_feedback_list(text, text, timestamptz, uuid, integer) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.admin_feedback_list(text, text, timestamptz, uuid, integer) TO authenticated;


/* ── 4. đổi trạng thái / ghi chú ── */
-- p_note NULL = giữ nguyên ghi chú; '' (sau btrim) = xoá ghi chú. Không đổi gì
-- thì không ghi nhật ký. Không có hàm xoá: muốn bỏ thì đặt 'wontfix'.
CREATE OR REPLACE FUNCTION public.admin_feedback_set(
  p_id uuid,
  p_status text,
  p_note text DEFAULT NULL)
RETURNS jsonb
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = public
AS $$
DECLARE
  v_actor uuid := public.moderation_require(true);
  v_old   public.app_feedback;
  v_new   public.app_feedback;
  v_note  text;
BEGIN
  IF p_status IS NULL OR p_status NOT IN ('new', 'in_progress', 'done', 'wontfix') THEN
    RAISE EXCEPTION 'invalid status' USING ERRCODE = '22023';
  END IF;

  SELECT * INTO v_old FROM app_feedback WHERE id = p_id FOR UPDATE;
  IF NOT FOUND THEN
    RAISE EXCEPTION 'feedback not found' USING ERRCODE = 'P0002';
  END IF;

  v_note := CASE WHEN p_note IS NULL THEN v_old.admin_note ELSE nullif(btrim(p_note), '') END;

  IF v_old.status = p_status AND v_old.admin_note IS NOT DISTINCT FROM v_note THEN
    RETURN public.feedback_row_json(v_old);
  END IF;

  UPDATE app_feedback
     SET status = p_status, admin_note = v_note, updated_at = now()
   WHERE id = p_id
  RETURNING * INTO v_new;

  PERFORM public.moderation_log(
    v_actor, 'FEEDBACK_UPDATE', 'feedback', p_id, '',
    jsonb_build_object(
      'from', v_old.status, 'to', p_status,
      'note_changed', v_old.admin_note IS DISTINCT FROM v_note));

  RETURN public.feedback_row_json(v_new);
END;
$$;
REVOKE EXECUTE ON FUNCTION public.admin_feedback_set(uuid, text, text) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.admin_feedback_set(uuid, text, text) TO authenticated;


/* ── 5. admin đọc ảnh góp ý (để tạo link ký tạm) ── */
-- `my_app_role()` là SECURITY DEFINER và cấp cho authenticated; `app_role_of`
-- thì không, nên policy phải gọi qua nó. Chỉ SELECT: admin không sửa / xoá ảnh.
CREATE POLICY "Admins read feedback screenshots"
  ON storage.objects FOR SELECT TO authenticated
  USING (bucket_id = 'feedback' AND public.my_app_role() = 'admin');
