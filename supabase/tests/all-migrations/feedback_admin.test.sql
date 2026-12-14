-- Hộp thư góp ý cho admin (20261214090000_xsuite_feedback_admin) — chạy THẬT trên cụm có
-- MỌI migration (cần cả `app_feedback` của lõi lẫn `moderation_require` của Cộng đồng).
-- Một giao dịch rồi ROLLBACK.
--   G1 người thường, moderator, anon gọi hai RPC → 42501.
--   G2 admin: số đếm đúng, mới nhất trước, lọc loại, trang theo con trỏ, p_limit 0 chỉ đếm,
--      tham số sai → 22023.
--   G3 admin đổi trạng thái / ghi chú: trả dòng mới, updated_at đổi, nhật ký FEEDBACK_UPDATE
--      không chép ghi chú; không đổi gì thì không ghi; '' xoá ghi chú; NULL giữ; id lạ → P0002;
--      ghi chú quá 2000 ký tự → 23514.
--   G4 ảnh: admin đọc được ảnh trong thư mục người khác; người thường và moderator thì không.
--   G5 chủ vẫn không tự sửa được dòng của mình sau khi admin đổi.
\set ON_ERROR_STOP 1
BEGIN;
\set ADM '''ad000000-0000-4000-8000-0000000000ad'''
\set MOD '''a0000000-0000-4000-8000-0000000000d0'''
\set U '''c0000000-0000-4000-8000-00000000000c'''
INSERT INTO auth.users (id) VALUES (:ADM), (:MOD), (:U);
INSERT INTO app_roles (user_id, role) VALUES (:ADM, 'admin'), (:MOD, 'moderator');

CREATE OR REPLACE FUNCTION pg_temp.who(u text) RETURNS void LANGUAGE sql AS $$ SELECT set_config('request.jwt.claim.sub', u, false), set_config('request.jwt.claim.role', 'authenticated', false) $$;
CREATE OR REPLACE FUNCTION pg_temp.anon() RETURNS void LANGUAGE sql AS $$ SELECT set_config('request.jwt.claim.sub', '', false), set_config('request.jwt.claim.role', 'anon', false) $$;
CREATE OR REPLACE FUNCTION pg_temp.errcode(stmt text) RETURNS text LANGUAGE plpgsql AS $$ BEGIN EXECUTE stmt; RETURN 'ok'; EXCEPTION WHEN others THEN RETURN SQLSTATE; END $$;
GRANT EXECUTE ON ALL FUNCTIONS IN SCHEMA pg_temp TO authenticated, anon;

-- Dữ liệu: 3 góp ý mới của U (giờ tạo tách nhau), 1 đã xong; một ảnh trong thư mục U.
-- Trigger chặn spam đặt created_at = now(), nên sửa giờ sau khi chèn (chủ bảng, bỏ qua RLS).
INSERT INTO app_feedback (id, user_id, kind, message, screenshot_path) VALUES
  ('c0000000-0000-4000-8000-0000000000f1', :U, 'problem', 'Vòng calo nhảy hai lần',
   'c0000000-0000-4000-8000-00000000000c/c0000000-0000-4000-8000-0000000000f1.jpg'),
  ('c0000000-0000-4000-8000-0000000000f2', :U, 'idea', 'Kéo để đổi thứ tự bài tập', NULL),
  ('c0000000-0000-4000-8000-0000000000f3', :U, 'metric', 'Calo đã ăn hiện 870, phải ~1650', NULL),
  ('c0000000-0000-4000-8000-0000000000f4', :U, 'problem', 'Đổi ngôn ngữ bị mất', NULL);
UPDATE app_feedback SET created_at = now() - (substr(id::text, 36, 1)::int * interval '1 hour')
 WHERE user_id = :U;
UPDATE app_feedback SET status = 'done' WHERE id = 'c0000000-0000-4000-8000-0000000000f4';
INSERT INTO storage.objects (bucket_id, name)
  VALUES ('feedback', 'c0000000-0000-4000-8000-00000000000c/c0000000-0000-4000-8000-0000000000f1.jpg');

-- G1
SELECT pg_temp.who('c0000000-0000-4000-8000-00000000000c') \gset
SET ROLE authenticated;
DO $$ DECLARE e text; BEGIN
  e := pg_temp.errcode($q$SELECT admin_feedback_list()$q$);
  ASSERT e = '42501', format('G1 người thường đọc hộp thư — cần 42501, được %s', e);
  e := pg_temp.errcode($q$SELECT admin_feedback_set('c0000000-0000-4000-8000-0000000000f1', 'done')$q$);
  ASSERT e = '42501', format('G1 người thường đổi trạng thái — cần 42501, được %s', e);
END $$;
RESET ROLE;
SELECT pg_temp.who('a0000000-0000-4000-8000-0000000000d0') \gset
SET ROLE authenticated;
DO $$ DECLARE e text; BEGIN
  e := pg_temp.errcode($q$SELECT admin_feedback_list()$q$);
  ASSERT e = '42501', format('G1 moderator đọc hộp thư — cần 42501, được %s', e);
  e := pg_temp.errcode($q$SELECT admin_feedback_set('c0000000-0000-4000-8000-0000000000f1', 'done')$q$);
  ASSERT e = '42501', format('G1 moderator đổi trạng thái — cần 42501, được %s', e);
END $$;
RESET ROLE;
SELECT pg_temp.anon() \gset
SET ROLE anon;
DO $$ DECLARE e text; BEGIN
  e := pg_temp.errcode($q$SELECT admin_feedback_list()$q$);
  ASSERT e = '42501', format('G1 anon đọc hộp thư — cần 42501, được %s', e);
END $$;
RESET ROLE;

-- G2, G3
SELECT pg_temp.who('ad000000-0000-4000-8000-0000000000ad') \gset
SET ROLE authenticated;
DO $$
DECLARE
  r jsonb; e text; n int;
BEGIN
  -- G2
  r := admin_feedback_list();
  ASSERT r->'counts' = '{"new":3,"in_progress":0,"done":1,"wontfix":0}'::jsonb, format('G2 số đếm sai: %s', r->'counts');
  ASSERT jsonb_array_length(r->'items') = 3, 'G2 phải có 3 dòng mới';
  ASSERT r->'items'->0->>'id' = 'c0000000-0000-4000-8000-0000000000f1', 'G2 không phải mới nhất trước';
  ASSERT r->'items'->0->>'screenshot_path' LIKE 'c0000000-%/%.jpg', 'G2 thiếu đường dẫn ảnh';
  r := admin_feedback_list('new', 'idea');
  ASSERT jsonb_array_length(r->'items') = 1 AND r->'items'->0->>'kind' = 'idea', 'G2 lọc loại sai';
  r := admin_feedback_list('new', NULL, NULL, NULL, 2);
  ASSERT jsonb_array_length(r->'items') = 2, 'G2 p_limit 2 không ra 2 dòng';
  r := admin_feedback_list('new', NULL, (r->'items'->1->>'created_at')::timestamptz, (r->'items'->1->>'id')::uuid, 2);
  ASSERT jsonb_array_length(r->'items') = 1 AND r->'items'->0->>'id' = 'c0000000-0000-4000-8000-0000000000f3',
    format('G2 trang sau sai: %s', r->'items');
  r := admin_feedback_list('new', NULL, NULL, NULL, 0);
  ASSERT r->'items' = '[]'::jsonb AND (r->'counts'->>'new')::int = 3, 'G2 p_limit 0 phải chỉ đếm';
  e := pg_temp.errcode($q$SELECT admin_feedback_list('open')$q$);
  ASSERT e = '22023', format('G2 trạng thái lạ — cần 22023, được %s', e);
  e := pg_temp.errcode($q$SELECT admin_feedback_list('new', 'spam')$q$);
  ASSERT e = '22023', format('G2 loại lạ — cần 22023, được %s', e);
  e := pg_temp.errcode($q$SELECT admin_feedback_list('new', NULL, now(), NULL)$q$);
  ASSERT e = '22023', format('G2 con trỏ thiếu id — cần 22023, được %s', e);

  -- G3
  -- Admin không đọc thẳng bảng (RLS chỉ cho chủ): mọi đường đi qua RPC.
  SELECT count(*) INTO n FROM app_feedback;
  ASSERT n = 0, format('G3 admin đọc thẳng được bảng (%s dòng)', n);
  r := admin_feedback_set('c0000000-0000-4000-8000-0000000000f1', 'in_progress', '  Lặp lại được trên iOS 26  ');
  ASSERT r->>'status' = 'in_progress' AND r->>'admin_note' = 'Lặp lại được trên iOS 26', format('G3 dòng trả về sai: %s', r);
  ASSERT (r->>'updated_at')::timestamptz = now(), 'G3 updated_at không đặt lại';
  ASSERT (admin_feedback_list('in_progress')->'counts'->>'in_progress')::int = 1, 'G3 số đếm không theo trạng thái mới';
  r := admin_feedback_set('c0000000-0000-4000-8000-0000000000f1', 'in_progress', NULL);
  ASSERT r->>'admin_note' = 'Lặp lại được trên iOS 26', 'G3 note NULL phải giữ ghi chú';
  r := admin_feedback_set('c0000000-0000-4000-8000-0000000000f1', 'done', '   ');
  ASSERT r->>'status' = 'done' AND r->'admin_note' = 'null'::jsonb, 'G3 note rỗng phải xoá ghi chú';
  e := pg_temp.errcode($q$SELECT admin_feedback_set('c0000000-0000-4000-8000-0000000000ff', 'done')$q$);
  ASSERT e = 'P0002', format('G3 id lạ — cần P0002, được %s', e);
  e := pg_temp.errcode($q$SELECT admin_feedback_set('c0000000-0000-4000-8000-0000000000f2', 'closed')$q$);
  ASSERT e = '22023', format('G3 trạng thái lạ — cần 22023, được %s', e);
  e := pg_temp.errcode(format($q$SELECT admin_feedback_set('c0000000-0000-4000-8000-0000000000f2', 'new', %L)$q$, repeat('x', 2001)));
  ASSERT e = '23514', format('G3 ghi chú 2001 ký tự — cần 23514, được %s', e);

  -- G4
  SELECT count(*) INTO n FROM storage.objects WHERE bucket_id = 'feedback';
  ASSERT n = 1, format('G4 admin không thấy ảnh của người khác (%s)', n);
END $$;
RESET ROLE;

-- Nhật ký: 3 lần gọi có đổi (new→in_progress+note, giữ, in_progress→done+xoá note) → 2 dòng.
DO $$ DECLARE n int; BEGIN
  SELECT count(*) INTO n FROM moderation_audit_log WHERE action = 'FEEDBACK_UPDATE';
  ASSERT n = 2, format('G3 nhật ký phải có 2 dòng, có %s', n);
  ASSERT (SELECT metadata FROM moderation_audit_log WHERE action = 'FEEDBACK_UPDATE' ORDER BY id LIMIT 1)
    = '{"from":"new","to":"in_progress","note_changed":true}'::jsonb, 'G3 metadata nhật ký sai';
  ASSERT NOT EXISTS (SELECT 1 FROM moderation_audit_log WHERE metadata::text LIKE '%iOS 26%' OR reason LIKE '%iOS 26%'),
    'G3 nhật ký chép nội dung ghi chú';
  ASSERT (SELECT bool_and(target_type = 'feedback' AND actor_role = 'admin') FROM moderation_audit_log WHERE action = 'FEEDBACK_UPDATE'),
    'G3 nhật ký sai loại đích / vai';
END $$;

-- G4 (người thường khác, moderator)
INSERT INTO auth.users (id) VALUES ('d0000000-0000-4000-8000-00000000000d');
SELECT pg_temp.who('d0000000-0000-4000-8000-00000000000d') \gset
SET ROLE authenticated;
DO $$ BEGIN
  ASSERT (SELECT count(*) FROM storage.objects WHERE bucket_id = 'feedback') = 0, 'G4 người thường thấy ảnh góp ý của người khác';
END $$;
RESET ROLE;
SELECT pg_temp.who('a0000000-0000-4000-8000-0000000000d0') \gset
SET ROLE authenticated;
DO $$ BEGIN
  ASSERT (SELECT count(*) FROM storage.objects WHERE bucket_id = 'feedback') = 0, 'G4 moderator thấy ảnh góp ý';
END $$;
RESET ROLE;

-- G5
SELECT pg_temp.who('c0000000-0000-4000-8000-00000000000c') \gset
SET ROLE authenticated;
DO $$ BEGIN
  UPDATE app_feedback SET status = 'new', admin_note = NULL WHERE id = 'c0000000-0000-4000-8000-0000000000f1';
  ASSERT (SELECT status FROM app_feedback WHERE id = 'c0000000-0000-4000-8000-0000000000f1') = 'done',
    'G5 chủ tự sửa được trạng thái admin đã đặt';
END $$;
RESET ROLE;

\echo 'HỘP THƯ GÓP Ý ADMIN: G1–G5 xanh'
ROLLBACK;
