-- Công tắc tắt tạm tính năng AI (20261214140000_xsuite_ai_feature_switches) — chạy THẬT trên cụm có
-- MỌI migration. Một giao dịch rồi ROLLBACK.
--   S1 người thường, moderator, anon gọi hai RPC admin → 42501; authenticated không gọi được
--      `ai_feature_paused` (chỉ service_role) và không đọc được bảng.
--   S2 admin đọc: đủ 8 loại, mặc định bật.
--   S3 tắt cần lý do (thiếu / ngắn → 22023); loại lạ → 22023; tắt → `ai_feature_paused` = true,
--      nhật ký SET_AI_SWITCH; tắt lần hai không ghi thêm; bật lại → false, lý do bị xoá.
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

-- S1
SELECT pg_temp.who('c0000000-0000-4000-8000-00000000000c') \gset
SET ROLE authenticated;
DO $$ DECLARE e text; BEGIN
  e := pg_temp.errcode($q$SELECT admin_ai_switches()$q$);
  ASSERT e = '42501', format('S1 người thường đọc công tắc — cần 42501, được %s', e);
  e := pg_temp.errcode($q$SELECT admin_set_ai_switch('scan-food', false, 'tắt thử')$q$);
  ASSERT e = '42501', format('S1 người thường tắt — cần 42501, được %s', e);
  e := pg_temp.errcode($q$SELECT ai_feature_paused('scan-food')$q$);
  ASSERT e = '42501', format('S1 người thường gọi cổng — cần 42501, được %s', e);
  e := pg_temp.errcode($q$SELECT count(*) FROM ai_feature_switches$q$);
  ASSERT e = '42501', format('S1 người thường đọc bảng — cần 42501, được %s', e);
END $$;
RESET ROLE;
SELECT pg_temp.who('a0000000-0000-4000-8000-0000000000d0') \gset
SET ROLE authenticated;
DO $$ DECLARE e text; BEGIN
  e := pg_temp.errcode($q$SELECT admin_set_ai_switch('scan-food', false, 'moderator tắt')$q$);
  ASSERT e = '42501', format('S1 moderator tắt — cần 42501, được %s', e);
END $$;
RESET ROLE;
SELECT pg_temp.anon() \gset
SET ROLE anon;
DO $$ DECLARE e text; BEGIN
  e := pg_temp.errcode($q$SELECT admin_ai_switches()$q$);
  ASSERT e = '42501', format('S1 anon đọc công tắc — cần 42501, được %s', e);
END $$;
RESET ROLE;

-- S2, S3
SELECT pg_temp.who('ad000000-0000-4000-8000-0000000000ad') \gset
SET ROLE authenticated;
DO $$
DECLARE r jsonb; e text;
BEGIN
  r := admin_ai_switches();
  ASSERT jsonb_array_length(r) = 8, format('S2 phải đủ 8 loại: %s', r);
  ASSERT NOT EXISTS (SELECT 1 FROM jsonb_array_elements(r) x WHERE NOT (x->>'enabled')::boolean), 'S2 mặc định phải bật';

  e := pg_temp.errcode($q$SELECT admin_set_ai_switch('scan-food', false)$q$);
  ASSERT e = '22023', format('S3 tắt không lý do — cần 22023, được %s', e);
  e := pg_temp.errcode($q$SELECT admin_set_ai_switch('scan-food', false, 'ab')$q$);
  ASSERT e = '22023', format('S3 lý do ngắn — cần 22023, được %s', e);
  e := pg_temp.errcode($q$SELECT admin_set_ai_switch('ai-unknown', false, 'loại lạ')$q$);
  ASSERT e = '22023', format('S3 loại lạ — cần 22023, được %s', e);

  r := admin_set_ai_switch('scan-food', false, 'Nhà cung cấp nhận sai ảnh');
  ASSERT (SELECT NOT (x->>'enabled')::boolean AND x->>'reason' = 'Nhà cung cấp nhận sai ảnh'
            FROM jsonb_array_elements(r) x WHERE x->>'kind' = 'scan-food'), format('S3 tắt chưa ghi: %s', r);
  r := admin_set_ai_switch('scan-food', false, 'tắt lần hai');
END $$;
RESET ROLE;
DO $$ BEGIN
  ASSERT ai_feature_paused('scan-food'), 'S3 cổng phải báo đang tắt';
  ASSERT NOT ai_feature_paused('ai-meal-suggest'), 'S3 loại khác vẫn bật';
  ASSERT (SELECT count(*) FROM moderation_audit_log WHERE action = 'SET_AI_SWITCH' AND target_type = 'feature') = 1,
    'S3 tắt hai lần chỉ ghi một dòng nhật ký';
END $$;
SELECT pg_temp.who('ad000000-0000-4000-8000-0000000000ad') \gset
SET ROLE authenticated;
DO $$ DECLARE r jsonb; BEGIN
  r := admin_set_ai_switch('scan-food', true);
  ASSERT (SELECT (x->>'enabled')::boolean AND x->'reason' = 'null'::jsonb
            FROM jsonb_array_elements(r) x WHERE x->>'kind' = 'scan-food'), format('S3 bật lại sai: %s', r);
END $$;
RESET ROLE;
DO $$ BEGIN
  ASSERT NOT ai_feature_paused('scan-food'), 'S3 bật lại thì cổng phải mở';
  ASSERT (SELECT count(*) FROM moderation_audit_log WHERE action = 'SET_AI_SWITCH') = 2, 'S3 bật lại phải ghi nhật ký';
END $$;

ROLLBACK;
\echo 'CÔNG TẮC AI: S1–S3 xanh'
