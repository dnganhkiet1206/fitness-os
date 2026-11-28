-- Master Audit 28/11, phần lõi: SEC-08 (chiếm chỗ body_checks), SEC-22 (spend_ai_tokens mất bản ghi qua
-- nửa đêm UTC), SEC-23 (claim_quest_reward p_reason không giới hạn). Phần cộng đồng ở
-- 20261128120000_community_privacy_bounds.sql. CHƯA ÁP production: cần Kiệt duyệt từng lần (AGENTS.md).
--
-- ── SEC-08 ────────────────────────────────────────────────────────────────────────────────────────
-- `body_checks.photo_id` UNIQUE nhưng không kiểm ảnh thuộc người ghi: B ghi trước một hàng trỏ vào ảnh
-- của A thì A không ghi được nữa. Cùng mẫu "points at own" đã dùng cho buổi tập / bổ sung.
CREATE POLICY "Body check points at own photo" ON public.body_checks AS RESTRICTIVE FOR INSERT
  WITH CHECK (EXISTS (SELECT 1 FROM public.progress_photos ph WHERE ph.id = body_checks.photo_id AND ph.user_id = auth.uid()));
CREATE POLICY "Body check update points at own photo" ON public.body_checks AS RESTRICTIVE FOR UPDATE
  USING (true)
  WITH CHECK (EXISTS (SELECT 1 FROM public.progress_photos ph WHERE ph.id = body_checks.photo_id AND ph.user_id = auth.uid()));

-- ── SEC-22 ────────────────────────────────────────────────────────────────────────────────────────
-- Chỉ UPDATE: lượt gọi trước nửa đêm UTC, ghi token sau nửa đêm → không có hàng ngày mới → mất bản
-- ghi, trong khi khoản trừ credit vẫn chạy. Nay tạo hàng nếu chưa có (calls = 0: lượt gọi đã đếm ở
-- ngày cũ bởi claim, không đếm lại).
CREATE OR REPLACE FUNCTION public.spend_ai_tokens(p_kind text, p_tokens bigint, p_overage boolean)
RETURNS void
LANGUAGE plpgsql SECURITY DEFINER SET search_path = public
AS $$
DECLARE
  v_uid UUID := auth.uid();
BEGIN
  IF v_uid IS NULL THEN RETURN; END IF;
  IF p_kind IS NULL OR p_kind !~ '^[a-z0-9-]{1,40}$' THEN RETURN; END IF;
  -- Một con số vô lý không được phép thành một con số đang chạy: cùng luật mà
  -- `personal-model` và ngân sách xuất hiện đã ghi.
  IF p_tokens IS NULL OR p_tokens <= 0 OR p_tokens > 10000000 THEN RETURN; END IF;

  INSERT INTO public.ai_usage (user_id, day, kind, calls, tokens, overage_tokens)
  VALUES (v_uid, (now() AT TIME ZONE 'utc')::date, p_kind, 0, p_tokens, CASE WHEN p_overage THEN p_tokens ELSE 0 END)
  ON CONFLICT (user_id, day, kind) DO UPDATE
     SET tokens = ai_usage.tokens + EXCLUDED.tokens,
         overage_tokens = ai_usage.overage_tokens + EXCLUDED.overage_tokens;

  IF p_overage THEN
    UPDATE public.ai_credits
       SET tokens_remaining = tokens_remaining - LEAST(tokens_remaining, p_tokens),
           updated_at = now()
     WHERE user_id = v_uid;
  END IF;
END;
$$;

-- ── SEC-23 ────────────────────────────────────────────────────────────────────────────────────────
-- `claim_quest_reward` lưu `p_reason` nguyên (probe R2: 100.000 ký tự). Cắt 500 ký tự bằng trigger trên
-- sổ xu — không viết lại thân hàm (bản định nghĩa lại sẽ che các phép phá E2/Q3/D1/D2 của reverse.py).
CREATE OR REPLACE FUNCTION public.mascot_transactions_reason_cap()
RETURNS trigger
LANGUAGE plpgsql SET search_path = ''
AS $$
BEGIN
  IF NEW.reason IS NOT NULL AND char_length(NEW.reason) > 500 THEN
    NEW.reason := left(NEW.reason, 500);
  END IF;
  RETURN NEW;
END;
$$;
REVOKE EXECUTE ON FUNCTION public.mascot_transactions_reason_cap() FROM PUBLIC, anon, authenticated;
CREATE TRIGGER mascot_transactions_reason_cap BEFORE INSERT OR UPDATE OF reason ON public.mascot_transactions
  FOR EACH ROW EXECUTE FUNCTION public.mascot_transactions_reason_cap();
