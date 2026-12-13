-- In-app feedback (Kiệt approved 13/12/2026, mock `apps/ios/docs/design/mocks/feedback-system.html`).
-- One row per report: a problem, an idea, or a number that looks wrong. Users insert and read only
-- their own rows; status and admin notes are written by an admin RPC (slice 2), never by the owner.
-- Screenshots live in the PRIVATE bucket `feedback`, one folder per user. Not applied to production
-- until Kiệt approves it in chat.
--
-- Góp ý trong app (Kiệt duyệt 13/12/2026). Mỗi dòng một lần gửi: báo lỗi, đề xuất, hoặc một con số
-- trông sai. Người dùng chỉ chèn và đọc dòng của mình; trạng thái và ghi chú do admin đổi qua RPC
-- (Lát 2), chủ không sửa được. Ảnh chụp ở bucket RIÊNG TƯ `feedback`, mỗi người một thư mục.
-- Không chứa dữ liệu sức khoẻ ngoài con số được báo và ảnh chụp màn hình người dùng tự gửi.

CREATE TABLE public.app_feedback (
  -- id do app chọn lúc bấm Gửi: hàng đợi offline gửi lại không thành dòng thứ hai
  id uuid PRIMARY KEY,
  user_id uuid NOT NULL REFERENCES auth.users(id) ON DELETE CASCADE,
  kind text NOT NULL CHECK (kind IN ('problem', 'idea', 'metric')),
  message text NOT NULL CHECK (char_length(btrim(message)) BETWEEN 5 AND 2000),
  -- màn đang mở lúc gửi (tên màn của Telemetry), không phải URL
  screen text CHECK (char_length(screen) <= 80),
  -- chỉ khi kind = 'metric': chỉ số nào, app hiện gì, người dùng nghĩ là bao nhiêu
  metric text CHECK (char_length(metric) <= 80),
  shown_value text CHECK (char_length(shown_value) <= 80),
  expected_value text CHECK (char_length(expected_value) <= 80),
  -- `<user_id>/<id>.jpg` trong bucket `feedback`; NULL khi gửi lúc mất mạng
  screenshot_path text CHECK (char_length(screenshot_path) <= 200),
  app_version text CHECK (char_length(app_version) <= 40),
  os text CHECK (char_length(os) <= 40),
  device text CHECK (char_length(device) <= 60),
  locale text CHECK (char_length(locale) <= 20),
  status text NOT NULL DEFAULT 'new' CHECK (status IN ('new', 'in_progress', 'done', 'wontfix')),
  admin_note text CHECK (char_length(admin_note) <= 2000),
  created_at timestamptz NOT NULL DEFAULT now(),
  updated_at timestamptz NOT NULL DEFAULT now(),
  -- ảnh phải nằm trong thư mục của chính người gửi
  CHECK (screenshot_path IS NULL OR screenshot_path LIKE user_id::text || '/%')
);

CREATE INDEX app_feedback_user_created ON public.app_feedback (user_id, created_at DESC);
CREATE INDEX app_feedback_status_created ON public.app_feedback (status, created_at DESC);

ALTER TABLE public.app_feedback ENABLE ROW LEVEL SECURITY;

CREATE POLICY "Users can insert own feedback"
  ON public.app_feedback FOR INSERT TO authenticated
  WITH CHECK (auth.uid() = user_id AND status = 'new' AND admin_note IS NULL);

CREATE POLICY "Users can read own feedback"
  ON public.app_feedback FOR SELECT TO authenticated
  USING (auth.uid() = user_id);

REVOKE ALL ON public.app_feedback FROM anon;
-- Không có policy UPDATE / DELETE: RLS chặn chủ sửa hay xoá (như `ai_credits`, xem owner_rls).

-- ── giới hạn: 10 lần gửi mỗi giờ mỗi người ──
-- Chặn spam / vòng lặp lỗi, không phải để tiết kiệm. Đếm theo `NEW.user_id`, không theo
-- `auth.uid()`: service role chèn hộ cũng bị tính. Lỗi 54000 (program_limit_exceeded) để app
-- phân biệt với lỗi RLS.
CREATE OR REPLACE FUNCTION public.app_feedback_rate_limit()
RETURNS trigger
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = public
AS $$
BEGIN
  IF (SELECT count(*) FROM public.app_feedback
      WHERE user_id = NEW.user_id AND created_at > now() - interval '1 hour') >= 10 THEN
    RAISE EXCEPTION 'feedback rate limit: 10 per hour' USING ERRCODE = '54000';
  END IF;
  NEW.created_at := now();
  NEW.updated_at := now();
  RETURN NEW;
END;
$$;
REVOKE EXECUTE ON FUNCTION public.app_feedback_rate_limit() FROM PUBLIC, anon, authenticated;

CREATE TRIGGER app_feedback_rate_limit
  BEFORE INSERT ON public.app_feedback
  FOR EACH ROW EXECUTE FUNCTION public.app_feedback_rate_limit();

-- ── bucket ảnh chụp: RIÊNG TƯ, mỗi người một thư mục ──
INSERT INTO storage.buckets (id, name, public)
VALUES ('feedback', 'feedback', false)
ON CONFLICT (id) DO NOTHING;

-- 2 MiB, chỉ JPEG: app nén ảnh chụp màn hình trước khi gửi (~200–400 KB). Đọc lại số hàng như
-- `exercise_media_bucket`: UPDATE khớp 0 hàng không được im lặng.
DO $$
DECLARE
  touched integer;
BEGIN
  UPDATE storage.buckets
     SET public = false,
         file_size_limit = 2097152,
         allowed_mime_types = ARRAY['image/jpeg']
   WHERE id = 'feedback';
  GET DIAGNOSTICS touched = ROW_COUNT;
  IF touched <> 1 THEN
    RAISE EXCEPTION 'bucket feedback không tồn tại (UPDATE khớp % hàng)', touched;
  END IF;
END $$;

-- Chỉ chèn và đọc trong thư mục của mình. Không sửa, không xoá: ảnh là bằng chứng của báo cáo.
CREATE POLICY "Users upload own feedback screenshots"
  ON storage.objects FOR INSERT TO authenticated
  WITH CHECK (bucket_id = 'feedback' AND auth.uid()::text = (storage.foldername(name))[1]);

CREATE POLICY "Users read own feedback screenshots"
  ON storage.objects FOR SELECT TO authenticated
  USING (bucket_id = 'feedback' AND auth.uid()::text = (storage.foldername(name))[1]);
