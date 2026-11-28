-- Master Audit 28/11, phần cộng đồng: SEC-07 (oracle quan hệ), SEC-14 (dm_send workout không giới hạn).
-- Phần lõi (SEC-08, SEC-22, SEC-23) ở 20261128120100_audit_bounds.sql.
-- CHƯA ÁP production: cần Kiệt duyệt từng lần (AGENTS.md).
--
-- Không định nghĩa lại policy / hàm cũ nào ngoài `community_blocked_between` và `dm_can_message`:
-- bộ thử ngược (`b_reverse.py`) phá từng policy / hàm ở migration gốc — một bản định nghĩa lại về
-- sau sẽ che phép phá và làm bộ thử "rỗng nghĩa" (đo 28/11: định nghĩa lại 7 policy làm 4 ca 19/20/
-- 23/25 xanh sai). Giới hạn của dm_send đi bằng trigger, không viết lại thân hàm.
--
-- ── SEC-07 ────────────────────────────────────────────────────────────────────────────────────────
-- `community_blocked_between(a, b)` là SECURITY DEFINER, cấp cho `authenticated`: ai cũng hỏi được
-- "F có chặn G không" cho cặp bất kỳ. Không thể chỉ chặn người gọi không thuộc cặp ngay trong thân
-- definer: các hàm nội bộ hỏi về cặp không có người gọi (vd. nhắc tên: người được nhắc vs tác giả bài),
-- và trong thân definer không phân biệt được ai gọi. Nên:
-- * hàm chuyển sang SECURITY INVOKER. Gọi dưới vai người dùng (`authenticated` / `anon`: 7 policy, hoặc
--   gọi thẳng qua RPC) → chỉ trả lời khi người gọi là một bên, qua `community_blocked_with` (definer,
--   biết cả chiều "người kia chặn mình" mà RLS của community_blocks giấu). Gọi từ hàm SECURITY DEFINER
--   (vai chủ hàm) hay service role → đọc thẳng bảng như trước.
-- * đã soát trên cụm dựng từ đủ migration: cả 7 policy gọi hàm này đều có người gọi là một bên.
-- `dm_can_message`: không người gọi nào trong app (Swift 0) → thu hồi quyền gọi thẳng.

CREATE OR REPLACE FUNCTION public.community_blocked_with(p_other uuid)
RETURNS boolean
LANGUAGE sql STABLE SECURITY DEFINER SET search_path = public
AS $$
  SELECT EXISTS (
    SELECT 1 FROM public.community_blocks
    WHERE (blocker_id = auth.uid() AND blocked_id = p_other) OR (blocker_id = p_other AND blocked_id = auth.uid())
  );
$$;
REVOKE EXECUTE ON FUNCTION public.community_blocked_with(uuid) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.community_blocked_with(uuid) TO authenticated;

CREATE OR REPLACE FUNCTION public.community_blocked_between(a uuid, b uuid)
RETURNS boolean
LANGUAGE sql STABLE SECURITY INVOKER SET search_path = public
AS $$
  SELECT CASE
    WHEN current_user IN ('authenticated', 'anon') THEN
      CASE WHEN auth.uid() = a THEN public.community_blocked_with(b)
           WHEN auth.uid() = b THEN public.community_blocked_with(a)
           ELSE false END
    ELSE EXISTS (
      SELECT 1 FROM public.community_blocks
      WHERE (blocker_id = a AND blocked_id = b) OR (blocker_id = b AND blocked_id = a))
  END;
$$;

-- `dm_can_message`: thu hồi quyền gọi thẳng thay vì viết lại thân (bản viết lại che ca M6 của
-- b_reverse.py). Hàm nội bộ (dm_open, SECURITY DEFINER) vẫn gọi được.
REVOKE EXECUTE ON FUNCTION public.dm_can_message(uuid, uuid) FROM PUBLIC, anon, authenticated;

-- ── SEC-14 ────────────────────────────────────────────────────────────────────────────────────────
-- `dm_send` lưu `p_workout` nguyên, không giới hạn; tiêu đề vào `last_text` không cắt. App gửi object
-- nhỏ (title, volume_kg, exercises, pr, minutes — `DirectMessages.workoutJSON`): trần 2 KB, phải là
-- object; `last_text` ≤ 140 ký tự (nhánh chữ đã cắt 140 trong dm_send).
CREATE OR REPLACE FUNCTION public.dm_messages_workout_guard()
RETURNS trigger
LANGUAGE plpgsql SET search_path = ''
AS $$
BEGIN
  IF NEW.workout IS NOT NULL AND (jsonb_typeof(NEW.workout) <> 'object' OR octet_length(NEW.workout::text) > 2048) THEN
    RAISE EXCEPTION 'workout too large' USING ERRCODE = '22023';
  END IF;
  RETURN NEW;
END;
$$;
REVOKE EXECUTE ON FUNCTION public.dm_messages_workout_guard() FROM PUBLIC, anon, authenticated;
CREATE TRIGGER dm_messages_workout_guard BEFORE INSERT OR UPDATE OF workout ON public.dm_messages
  FOR EACH ROW EXECUTE FUNCTION public.dm_messages_workout_guard();

CREATE OR REPLACE FUNCTION public.dm_threads_last_text_cap()
RETURNS trigger
LANGUAGE plpgsql SET search_path = ''
AS $$
BEGIN
  IF NEW.last_text IS NOT NULL AND char_length(NEW.last_text) > 140 THEN
    NEW.last_text := left(NEW.last_text, 140);
  END IF;
  RETURN NEW;
END;
$$;
REVOKE EXECUTE ON FUNCTION public.dm_threads_last_text_cap() FROM PUBLIC, anon, authenticated;
CREATE TRIGGER dm_threads_last_text_cap BEFORE INSERT OR UPDATE OF last_text ON public.dm_threads
  FOR EACH ROW EXECUTE FUNCTION public.dm_threads_last_text_cap();
