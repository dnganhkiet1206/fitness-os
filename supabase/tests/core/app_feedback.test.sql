-- Góp ý trong app (20261213090000) — chạy THẬT, chỉ ở máy / CI, không đụng project nào.
-- Một giao dịch rồi ROLLBACK.
--
-- App gửi bằng `upsert(onConflict: 'id', ignoreDuplicates: true)` (PostgREST → INSERT … ON
-- CONFLICT (id) DO NOTHING), chạy bằng quyền người dùng thật:
--   F1 gửi rồi GỬI LẠI cùng id (hàng đợi offline phát lại): một dòng.
--   F2 chủ không tự đặt trạng thái / ghi chú admin lúc chèn, không sửa được sau đó.
--   F3 CHECK: tin quá ngắn, loại lạ, ảnh ở thư mục người khác → 23514.
--   F4 B không thấy dòng của A.
--   F5 dòng thứ 11 trong một giờ → 54000.
--   F6 ảnh: B chỉ tải vào thư mục của mình trong bucket `feedback`; bucket riêng tư.
\set ON_ERROR_STOP 1
BEGIN;
\set A '''fa000000-0000-4000-8000-00000000000a'''
\set B '''fb000000-0000-4000-8000-00000000000b'''
INSERT INTO auth.users (id) VALUES (:A), (:B);

CREATE OR REPLACE FUNCTION pg_temp.who(u text) RETURNS void LANGUAGE sql AS $$ SELECT set_config('request.jwt.claim.sub', u, false), set_config('request.jwt.claim.role', 'authenticated', false) $$;
CREATE OR REPLACE FUNCTION pg_temp.errcode(stmt text) RETURNS text LANGUAGE plpgsql AS $$ BEGIN EXECUTE stmt; RETURN 'ok'; EXCEPTION WHEN others THEN RETURN SQLSTATE; END $$;
GRANT EXECUTE ON ALL FUNCTIONS IN SCHEMA pg_temp TO authenticated;

SET ROLE service_role;
INSERT INTO app_feedback (id, user_id, kind, message) VALUES
  ('fa000000-0000-4000-8000-0000000000f1', :A, 'idea', 'Thêm chế độ tối cho Koa');
RESET ROLE;

SELECT pg_temp.who('fb000000-0000-4000-8000-00000000000b') \gset
SET ROLE authenticated;

DO $$
DECLARE
  ins text := $q$INSERT INTO app_feedback (id, user_id, kind, message, screen, screenshot_path)
    VALUES ('fb000000-0000-4000-8000-0000000000f1', 'fb000000-0000-4000-8000-00000000000b', 'problem',
            'Vòng calo nhảy hai lần', 'nutrition', 'fb000000-0000-4000-8000-00000000000b/fb000000-0000-4000-8000-0000000000f1.jpg')
    ON CONFLICT (id) DO NOTHING$q$;
  e text; n int;
BEGIN
  -- F1
  EXECUTE ins; EXECUTE ins;
  SELECT count(*) INTO n FROM app_feedback WHERE user_id = 'fb000000-0000-4000-8000-00000000000b';
  ASSERT n = 1, format('F1 gửi lại thành %s dòng', n);
  ASSERT (SELECT status FROM app_feedback WHERE id = 'fb000000-0000-4000-8000-0000000000f1') = 'new', 'F1 trạng thái mặc định không phải new';

  -- F2
  e := pg_temp.errcode($q$INSERT INTO app_feedback (id, user_id, kind, message, status)
    VALUES (gen_random_uuid(), 'fb000000-0000-4000-8000-00000000000b', 'idea', 'Tự đóng báo cáo', 'done')$q$);
  ASSERT e = '42501', format('F2 chủ tự đặt status — cần 42501, được %s', e);
  e := pg_temp.errcode($q$INSERT INTO app_feedback (id, user_id, kind, message, admin_note)
    VALUES (gen_random_uuid(), 'fb000000-0000-4000-8000-00000000000b', 'idea', 'Tự ghi chú admin', 'ok')$q$);
  ASSERT e = '42501', format('F2 chủ tự ghi admin_note — cần 42501, được %s', e);
  UPDATE app_feedback SET status = 'done' WHERE id = 'fb000000-0000-4000-8000-0000000000f1';
  DELETE FROM app_feedback WHERE id = 'fb000000-0000-4000-8000-0000000000f1';
  ASSERT (SELECT status FROM app_feedback WHERE id = 'fb000000-0000-4000-8000-0000000000f1') = 'new',
    'F2 chủ sửa hoặc xoá được góp ý đã gửi';

  -- F3
  e := pg_temp.errcode($q$INSERT INTO app_feedback (id, user_id, kind, message)
    VALUES (gen_random_uuid(), 'fb000000-0000-4000-8000-00000000000b', 'problem', '  ab  ')$q$);
  ASSERT e = '23514', format('F3 tin 2 ký tự — cần 23514, được %s', e);
  e := pg_temp.errcode($q$INSERT INTO app_feedback (id, user_id, kind, message)
    VALUES (gen_random_uuid(), 'fb000000-0000-4000-8000-00000000000b', 'spam', 'Loại không có')$q$);
  ASSERT e = '23514', format('F3 loại lạ — cần 23514, được %s', e);
  e := pg_temp.errcode($q$INSERT INTO app_feedback (id, user_id, kind, message, screenshot_path)
    VALUES (gen_random_uuid(), 'fb000000-0000-4000-8000-00000000000b', 'problem', 'Ảnh của người khác',
            'fa000000-0000-4000-8000-00000000000a/x.jpg')$q$);
  ASSERT e = '23514', format('F3 ảnh ngoài thư mục mình — cần 23514, được %s', e);

  -- F4
  SELECT count(*) INTO n FROM app_feedback WHERE user_id = 'fa000000-0000-4000-8000-00000000000a';
  ASSERT n = 0, 'F4 B thấy góp ý của A';
  e := pg_temp.errcode($q$INSERT INTO app_feedback (id, user_id, kind, message)
    VALUES (gen_random_uuid(), 'fa000000-0000-4000-8000-00000000000a', 'problem', 'Gửi dưới tên A')$q$);
  ASSERT e = '42501', format('F4 B gửi dưới tên A — cần 42501, được %s', e);

  -- F5: đã có 1 dòng; thêm 9 nữa là 10, dòng thứ 11 bị chặn.
  FOR i IN 1..9 LOOP
    EXECUTE format($q$INSERT INTO app_feedback (id, user_id, kind, message)
      VALUES (gen_random_uuid(), 'fb000000-0000-4000-8000-00000000000b', 'idea', 'Ý tưởng số %s')$q$, i);
  END LOOP;
  e := pg_temp.errcode($q$INSERT INTO app_feedback (id, user_id, kind, message)
    VALUES (gen_random_uuid(), 'fb000000-0000-4000-8000-00000000000b', 'idea', 'Lần thứ mười một')$q$);
  ASSERT e = '54000', format('F5 lần thứ 11 trong giờ — cần 54000, được %s', e);

  -- F6
  e := pg_temp.errcode($q$INSERT INTO storage.objects (bucket_id, name)
    VALUES ('feedback', 'fb000000-0000-4000-8000-00000000000b/a.jpg')$q$);
  ASSERT e = 'ok', format('F6 B không tải được ảnh vào thư mục của mình (%s)', e);
  e := pg_temp.errcode($q$INSERT INTO storage.objects (bucket_id, name)
    VALUES ('feedback', 'fa000000-0000-4000-8000-00000000000a/b.jpg')$q$);
  ASSERT e = '42501', format('F6 B tải ảnh vào thư mục của A — cần 42501, được %s', e);
END $$;
RESET ROLE;

DO $$ BEGIN
  ASSERT (SELECT NOT public FROM storage.buckets WHERE id = 'feedback'), 'F6 bucket feedback không riêng tư';
  ASSERT (SELECT file_size_limit FROM storage.buckets WHERE id = 'feedback') = 2097152, 'F6 bucket feedback thiếu trần dung lượng';
END $$;

\echo 'GÓP Ý TRONG APP: F1–F6 xanh'
ROLLBACK;
