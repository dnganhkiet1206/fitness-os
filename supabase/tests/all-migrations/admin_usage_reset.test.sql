-- Admin reset lượt AI hôm nay (20261216090000_xsuite_admin_ai_usage_reset) — chạy THẬT trên cụm có
-- MỌI migration. Một giao dịch rồi ROLLBACK.
--   R1 người thường, moderator, anon gọi → 42501; người thường không đọc được sổ reset.
--   R2 một tính năng: chỉ tính năng đó về 0; tính năng khác, ngày hôm qua, token không đổi; sổ ghi
--      số cũ; nhật ký RESET_AI_USAGE đích user.
--   R3 mọi tính năng (p_kind NULL): tất cả hôm nay về 0, mỗi tính năng một dòng sổ.
--   R4 không còn gì để reset → nothing_to_reset, không ghi sổ, không ghi nhật ký.
--   R5 lý do ngắn / kind sai dạng → 22023; người lạ → P0002.
--   R6 số dư token và giữ chỗ không đổi.
--   R7 sau reset, reserve_ai_operation cho gọi lại (lượt free mới).
--   R8 giới hạn 20 lần / 24 giờ mỗi admin → 54000.
\set ON_ERROR_STOP 1
BEGIN;
\set ADM '''ad000000-0000-4000-8000-0000000000ae'''
\set MOD '''a0000000-0000-4000-8000-0000000000d1'''
\set U '''c0000000-0000-4000-8000-00000000001c'''
\set W '''c0000000-0000-4000-8000-00000000001d'''
INSERT INTO auth.users (id, email) VALUES (:ADM, 'admin2@test'), (:MOD, 'mod2@test'), (:U, 'u2@test'), (:W, 'w2@test');
INSERT INTO app_roles (user_id, role) VALUES (:ADM, 'admin'), (:MOD, 'moderator');

CREATE OR REPLACE FUNCTION pg_temp.who(u text) RETURNS void LANGUAGE sql AS $$ SELECT set_config('request.jwt.claim.sub', u, false), set_config('request.jwt.claim.role', 'authenticated', false) $$;
CREATE OR REPLACE FUNCTION pg_temp.anon() RETURNS void LANGUAGE sql AS $$ SELECT set_config('request.jwt.claim.sub', '', false), set_config('request.jwt.claim.role', 'anon', false) $$;
CREATE OR REPLACE FUNCTION pg_temp.errcode(stmt text) RETURNS text LANGUAGE plpgsql AS $$ BEGIN EXECUTE stmt; RETURN 'ok'; EXCEPTION WHEN others THEN RETURN SQLSTATE; END $$;
GRANT EXECUTE ON ALL FUNCTIONS IN SCHEMA pg_temp TO authenticated, anon;

-- U hôm nay: ai-coach 60 (hết lượt free), scan-food 5, ai-meal-suggest 2; hôm qua ai-coach 9.
INSERT INTO ai_usage (user_id, day, kind, calls, tokens) VALUES
  (:U, (now() AT TIME ZONE 'utc')::date, 'ai-coach', 60, 1234),
  (:U, (now() AT TIME ZONE 'utc')::date, 'scan-food', 5, 0),
  (:U, (now() AT TIME ZONE 'utc')::date, 'ai-meal-suggest', 2, 0),
  (:U, (now() AT TIME ZONE 'utc')::date - 1, 'ai-coach', 9, 0);
INSERT INTO ai_credits (user_id, tokens_remaining, tokens_reserved) VALUES (:U, 7000, 0);

-- R1
SELECT pg_temp.who('c0000000-0000-4000-8000-00000000001c') \gset
SET ROLE authenticated;
DO $$ DECLARE e text; BEGIN
  e := pg_temp.errcode($q$SELECT admin_reset_ai_usage('c0000000-0000-4000-8000-00000000001c', NULL, 'tự reset')$q$);
  ASSERT e = '42501', format('R1 người thường tự reset — cần 42501, được %s', e);
  e := pg_temp.errcode($q$SELECT count(*) FROM ai_admin_usage_resets$q$);
  ASSERT e = '42501', format('R1 người thường đọc sổ reset — cần 42501, được %s', e);
END $$;
RESET ROLE;
SELECT pg_temp.who('a0000000-0000-4000-8000-0000000000d1') \gset
SET ROLE authenticated;
DO $$ DECLARE e text; BEGIN
  e := pg_temp.errcode($q$SELECT admin_reset_ai_usage('c0000000-0000-4000-8000-00000000001c', NULL, 'moderator thử')$q$);
  ASSERT e = '42501', format('R1 moderator reset — cần 42501, được %s', e);
END $$;
RESET ROLE;
SELECT pg_temp.anon() \gset
SET ROLE anon;
DO $$ DECLARE e text; BEGIN
  e := pg_temp.errcode($q$SELECT admin_reset_ai_usage('c0000000-0000-4000-8000-00000000001c', NULL, 'anon thử')$q$);
  ASSERT e = '42501', format('R1 anon reset — cần 42501, được %s', e);
END $$;
RESET ROLE;

-- R2, R5
SELECT pg_temp.who('ad000000-0000-4000-8000-0000000000ae') \gset
SET ROLE authenticated;
DO $$ DECLARE r jsonb; e text; BEGIN
  e := pg_temp.errcode($q$SELECT admin_reset_ai_usage('c0000000-0000-4000-8000-00000000001c', NULL, 'x')$q$);
  ASSERT e = '22023', format('R5 lý do ngắn — cần 22023, được %s', e);
  e := pg_temp.errcode($q$SELECT admin_reset_ai_usage('c0000000-0000-4000-8000-00000000001c', 'AI Coach; drop', 'lý do đủ dài')$q$);
  ASSERT e = '22023', format('R5 kind sai dạng — cần 22023, được %s', e);
  e := pg_temp.errcode($q$SELECT admin_reset_ai_usage('c0000000-0000-4000-8000-0000000000ff', NULL, 'lý do đủ dài')$q$);
  ASSERT e = 'P0002', format('R5 người lạ — cần P0002, được %s', e);

  r := admin_reset_ai_usage('c0000000-0000-4000-8000-00000000001c', 'ai-coach', 'Coach lỗi cả buổi sáng');
  ASSERT r->>'status' = 'reset', format('R2 status: %s', r);
  ASSERT (r->>'calls_reset')::int = 60, format('R2 calls_reset: %s', r);
END $$;
RESET ROLE;
DO $$ BEGIN
  ASSERT (SELECT calls FROM ai_usage WHERE user_id = 'c0000000-0000-4000-8000-00000000001c'
           AND day = (now() AT TIME ZONE 'utc')::date AND kind = 'ai-coach') = 0, 'R2 ai-coach hôm nay phải về 0';
  ASSERT (SELECT tokens FROM ai_usage WHERE user_id = 'c0000000-0000-4000-8000-00000000001c'
           AND day = (now() AT TIME ZONE 'utc')::date AND kind = 'ai-coach') = 1234, 'R2 token của ngày không đổi';
  ASSERT (SELECT calls FROM ai_usage WHERE user_id = 'c0000000-0000-4000-8000-00000000001c'
           AND day = (now() AT TIME ZONE 'utc')::date AND kind = 'scan-food') = 5, 'R2 scan-food không đổi';
  ASSERT (SELECT calls FROM ai_usage WHERE user_id = 'c0000000-0000-4000-8000-00000000001c'
           AND day = (now() AT TIME ZONE 'utc')::date - 1 AND kind = 'ai-coach') = 9, 'R2 hôm qua không đổi';
  ASSERT (SELECT count(*) FROM ai_admin_usage_resets
           WHERE user_id = 'c0000000-0000-4000-8000-00000000001c' AND kind = 'ai-coach' AND calls_before = 60
             AND actor_id = 'ad000000-0000-4000-8000-0000000000ae') = 1, 'R2 sổ reset ghi số cũ';
  ASSERT (SELECT count(*) FROM moderation_audit_log
           WHERE action = 'RESET_AI_USAGE' AND target_type = 'user'
             AND target_id = 'c0000000-0000-4000-8000-00000000001c') = 1, 'R2 nhật ký RESET_AI_USAGE';
END $$;

-- R3, R4
SELECT pg_temp.who('ad000000-0000-4000-8000-0000000000ae') \gset
SET ROLE authenticated;
DO $$ DECLARE r jsonb; BEGIN
  r := admin_reset_ai_usage('c0000000-0000-4000-8000-00000000001c', NULL, 'Hỗ trợ khách hàng');
  ASSERT r->>'status' = 'reset' AND (r->>'calls_reset')::int = 7, format('R3 mọi tính năng: %s', r);
  ASSERT jsonb_array_length(r->'kinds') = 2, format('R3 hai tính năng còn lượt: %s', r);
  r := admin_reset_ai_usage('c0000000-0000-4000-8000-00000000001c', NULL, 'Bấm lại lần nữa');
  ASSERT r->>'status' = 'nothing_to_reset' AND (r->>'calls_reset')::int = 0, format('R4: %s', r);
END $$;
RESET ROLE;
DO $$ BEGIN
  ASSERT (SELECT coalesce(sum(calls), 0) FROM ai_usage WHERE user_id = 'c0000000-0000-4000-8000-00000000001c'
           AND day = (now() AT TIME ZONE 'utc')::date) = 0, 'R3 hôm nay phải về 0 hết';
  ASSERT (SELECT count(*) FROM ai_admin_usage_resets WHERE user_id = 'c0000000-0000-4000-8000-00000000001c') = 3,
    'R3/R4 sổ: 1 + 2 dòng, lần trống không ghi';
  ASSERT (SELECT count(*) FROM moderation_audit_log WHERE action = 'RESET_AI_USAGE'
           AND target_id = 'c0000000-0000-4000-8000-00000000001c') = 2, 'R4 lần trống không ghi nhật ký';
  -- R6
  ASSERT (SELECT tokens_remaining FROM ai_credits WHERE user_id = 'c0000000-0000-4000-8000-00000000001c') = 7000
    AND (SELECT tokens_reserved FROM ai_credits WHERE user_id = 'c0000000-0000-4000-8000-00000000001c') = 0,
    'R6 token không đổi';
END $$;

-- R7: reset xong thì lượt kế tiếp là lượt free ('ok'), không phải trả phí.
DO $$ DECLARE g text; BEGIN
  SELECT r.gate INTO g FROM reserve_ai_operation('c0000000-0000-4000-8000-00000000001c', 'ai-coach',
    'key-reset-0000000001', repeat('b', 64)) r;
  ASSERT g = 'ok', format('R7 sau reset phải là lượt free, được %s', g);
END $$;

-- R8: R2 + R3 là 2 lần, đệm thêm 18 lần = 20 trong 24 giờ; lần 21 bị chặn.
INSERT INTO ai_admin_usage_resets (batch_id, user_id, actor_id, day, kind, calls_before, reason, created_at)
SELECT gen_random_uuid(), 'c0000000-0000-4000-8000-00000000001d', 'ad000000-0000-4000-8000-0000000000ae',
       (now() AT TIME ZONE 'utc')::date, 'ai-coach', 1, 'đệm giới hạn', now() - make_interval(mins => g)
  FROM generate_series(1, 18) g;
INSERT INTO ai_usage (user_id, day, kind, calls) VALUES
  ('c0000000-0000-4000-8000-00000000001d', (now() AT TIME ZONE 'utc')::date, 'ai-coach', 3);
SELECT pg_temp.who('ad000000-0000-4000-8000-0000000000ae') \gset
SET ROLE authenticated;
DO $$ DECLARE e text; BEGIN
  e := pg_temp.errcode($q$SELECT admin_reset_ai_usage('c0000000-0000-4000-8000-00000000001d', NULL, 'lần thứ hai mươi mốt')$q$);
  ASSERT e = '54000', format('R8 quá 20 lần / 24 giờ — cần 54000, được %s', e);
END $$;
RESET ROLE;

ROLLBACK;
\echo 'RESET LƯỢT AI: R1–R8 xanh'
