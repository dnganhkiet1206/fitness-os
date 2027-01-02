-- Chạy SAU bản nháp gỡ Cộng đồng.
--   S1 không còn bảng, hàm, trigger, policy nào của Cộng đồng; không hàm nào còn nhắc tới chúng.
--   S2 mọi bảng khác giữ nguyên số dòng; hàm được giữ không mất, không thêm, quyền gọi không đổi.
--   S3 lưu, sửa, xoá buổi tập vẫn chạy (trigger cũ nằm trên bảng này).
--   S4 ba hàm quản trị: tên lấy từ `profiles`, tìm theo tên / email, ký tự % và _ hiểu đúng nghĩa đen;
--      người làm không có hồ sơ vẫn trả id, hệ thống trả null.
--   S5 người thường và anon vẫn bị chặn.
--   S6 đổi vai trò vẫn ghi nhật ký; xoá tài khoản vẫn xoá sạch theo.
\set ON_ERROR_STOP 1
DO $$ DECLARE bad text; r record; n bigint; BEGIN
  SELECT string_agg(relname, ', ') INTO bad FROM pg_class WHERE relnamespace = 'public'::regnamespace AND relname ~ '^(community|dm)_';
  ASSERT bad IS NULL, 'S1 còn: ' || bad;
  SELECT string_agg(proname, ', ') INTO bad FROM pg_proc WHERE pronamespace = 'public'::regnamespace
    AND (proname ~ '^(community|dm|mod)_' OR prosrc ~ '\m(community|dm)_[a-z]' OR prosrc ~ '\mmod_[a-z]');
  ASSERT bad IS NULL, 'S1 hàm còn nhắc tới Cộng đồng: ' || bad;
  SELECT string_agg(policyname, ', ') INTO bad FROM pg_policies WHERE coalesce(qual, '') || coalesce(with_check, '') ~ '\m(community|dm)_';
  ASSERT bad IS NULL, 'S1 policy còn nhắc: ' || bad;

  FOR r IN SELECT * FROM test_keep.counts LOOP
    EXECUTE format('SELECT count(*) FROM public.%I', r.t) INTO n;
    ASSERT n = r.n, format('S2 bảng %s: trước %s, sau %s', r.t, r.n, n);
  END LOOP;
  SELECT string_agg(f, ', ') INTO bad FROM test_keep.fns k
    WHERE NOT EXISTS (SELECT 1 FROM pg_proc p WHERE p.pronamespace = 'public'::regnamespace
                       AND p.oid::regprocedure::text = k.f AND p.proacl::text IS NOT DISTINCT FROM k.acl)
      AND f !~ '^(community_|dm_|mod_|share_(progress|recipe|workout)|claim_community_challenge)'
      AND f !~ '^(admin_art|admin_add_art|admin_set_art_active|moderation_(apply|close_appeals|close_reports|lock_target|notify|open_reporters))\(';
  ASSERT bad IS NULL, 'S2 hàm lẽ ra được giữ: ' || bad;
  ASSERT NOT EXISTS (SELECT 1 FROM pg_proc p WHERE pronamespace = 'public'::regnamespace
                      AND p.oid::regprocedure::text NOT IN (SELECT f FROM test_keep.fns)), 'S2 có hàm mới ngoài dự kiến';
END $$;

BEGIN;
CREATE FUNCTION pg_temp.who(u text) RETURNS void LANGUAGE sql AS $$ SELECT set_config('request.jwt.claim.sub', u, false), set_config('request.jwt.claim.role', CASE WHEN u = '' THEN 'anon' ELSE 'authenticated' END, false) $$;
CREATE FUNCTION pg_temp.errcode(stmt text) RETURNS text LANGUAGE plpgsql AS $$ BEGIN EXECUTE stmt; RETURN 'ok'; EXCEPTION WHEN others THEN RETURN SQLSTATE; END $$;
GRANT EXECUTE ON ALL FUNCTIONS IN SCHEMA pg_temp TO authenticated, anon;

SELECT pg_temp.who('5a000000-0000-4000-8000-000000000002') \gset
SET ROLE authenticated;
DO $$ DECLARE v uuid; q text; BEGIN
  INSERT INTO workout_sessions (user_id, sets, volume_load) VALUES (auth.uid(), '[]', 100) RETURNING id INTO v;
  UPDATE workout_sessions SET volume_load = 120 WHERE id = v;
  ASSERT (SELECT volume_load FROM workout_sessions WHERE id = v) = 120, 'S3 sửa buổi tập';
  DELETE FROM workout_sessions WHERE id = v;
  ASSERT NOT EXISTS (SELECT 1 FROM workout_sessions WHERE id = v), 'S3 xoá buổi tập';
  FOREACH q IN ARRAY ARRAY['SELECT admin_users()', 'SELECT admin_audit()', 'SELECT admin_user(auth.uid())'] LOOP
    ASSERT pg_temp.errcode(q) = '42501', 'S5 người thường gọi được: ' || q;
  END LOOP;
END $$;
RESET ROLE;
SELECT pg_temp.who('') \gset
SET ROLE anon;
DO $$ BEGIN ASSERT pg_temp.errcode('SELECT admin_users()') = '42501', 'S5 anon gọi được admin_users'; END $$;
RESET ROLE;

SELECT pg_temp.who('5a000000-0000-4000-8000-000000000001') \gset
SET ROLE authenticated;
DO $$ DECLARE j jsonb; BEGIN
  j := admin_users('an 100%_X');
  ASSERT jsonb_array_length(j) = 1 AND j->0->>'display_name' = 'An 100%_x' AND j->0->>'email' = 'an@test', 'S4 tìm theo tên: ' || j;
  ASSERT jsonb_array_length(admin_users('%%%')) = 0, 'S4 % phải là chữ, không phải ký tự đại diện';
  j := admin_users('BINH@test');
  ASSERT jsonb_array_length(j) = 1 AND j->0->'display_name' = 'null' AND j->0->>'role' = 'user', 'S4 người chưa có hồ sơ: ' || j;
  ASSERT jsonb_array_length(admin_users()) = 3, 'S4 danh sách đủ người';
  j := admin_user('5a000000-0000-4000-8000-000000000002');
  ASSERT j->'profile'->>'display_name' = 'An 100%_x' AND jsonb_array_length(j->'history') = 1, 'S4 chi tiết: ' || j;
  ASSERT pg_temp.errcode($q$SELECT admin_user(gen_random_uuid())$q$) = 'P0002', 'S4 người lạ';
  j := admin_audit();
  ASSERT jsonb_array_length(j) = 3 AND j->0->'actor' = 'null' AND j->1->'actor'->>'display_name' = 'Boss', 'S4 nhật ký: ' || j;
  ASSERT jsonb_array_length(admin_audit(p_action => 'HIDE_POST')) = 1, 'S4 dòng cũ của Cộng đồng vẫn đọc được';
  PERFORM admin_set_role('5a000000-0000-4000-8000-000000000003', 'admin', 'thử vai trò');
  ASSERT admin_audit()->0->>'reason' = 'thử vai trò', 'S6 đổi vai trò phải vào nhật ký';
END $$;
RESET ROLE;
DELETE FROM auth.users WHERE id = '5a000000-0000-4000-8000-000000000002';
DO $$ BEGIN
  ASSERT NOT EXISTS (SELECT 1 FROM profiles WHERE user_id = '5a000000-0000-4000-8000-000000000002')
     AND NOT EXISTS (SELECT 1 FROM workout_templates WHERE user_id = '5a000000-0000-4000-8000-000000000002'), 'S6 xoá tài khoản';
END $$;
ROLLBACK;
