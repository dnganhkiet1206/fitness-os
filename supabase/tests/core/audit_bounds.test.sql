-- Master Audit 28/11 SEC-08, SEC-22, SEC-23 (`20261128120100_audit_bounds.sql`).
-- Người dùng riêng; một giao dịch rồi ROLLBACK.
\set ON_ERROR_STOP 1
BEGIN;
\set A '''ab080000-0000-4000-8000-00000000000a'''
\set B '''ab080000-0000-4000-8000-00000000000b'''
INSERT INTO auth.users (id) VALUES (:A), (:B);

CREATE OR REPLACE FUNCTION pg_temp.who(u text) RETURNS void LANGUAGE sql AS $$ SELECT set_config('request.jwt.claim.sub', u, false), set_config('request.jwt.claim.role', 'authenticated', false) $$;
CREATE OR REPLACE FUNCTION pg_temp.errcode(stmt text) RETURNS text LANGUAGE plpgsql AS $$ BEGIN EXECUTE stmt; RETURN 'ok'; EXCEPTION WHEN others THEN RETURN SQLSTATE; END $$;
GRANT EXECUTE ON ALL FUNCTIONS IN SCHEMA pg_temp TO authenticated;

-- Ảnh của A.
SET ROLE service_role;
INSERT INTO progress_photos (id, user_id, photo_url, date) VALUES ('ab080000-0000-4000-8000-0000000000f0', :A, 'ab/1.jpg', current_date);
RESET ROLE;

-- ── AB1–AB2: B không chiếm chỗ body_check trên ảnh của A (SEC-08) ──
SELECT pg_temp.who('ab080000-0000-4000-8000-00000000000b'); SET ROLE authenticated;
DO $$ BEGIN ASSERT pg_temp.errcode($q$INSERT INTO body_checks (user_id, photo_id, body_fat_pct, body_fat_low, body_fat_high, confidence) VALUES ('ab080000-0000-4000-8000-00000000000b', 'ab080000-0000-4000-8000-0000000000f0', 15, 13, 17, 'medium')$q$) <> 'ok', 'AB1 B ghi được body_check trên ảnh của A'; END $$;
RESET ROLE;
SELECT pg_temp.who('ab080000-0000-4000-8000-00000000000a'); SET ROLE authenticated;
DO $$ BEGIN ASSERT pg_temp.errcode($q$INSERT INTO body_checks (user_id, photo_id, body_fat_pct, body_fat_low, body_fat_high, confidence) VALUES ('ab080000-0000-4000-8000-00000000000a', 'ab080000-0000-4000-8000-0000000000f0', 15, 13, 17, 'medium')$q$) = 'ok', 'AB2 A không ghi được body_check trên ảnh của mình'; END $$;
RESET ROLE;

-- ── AB3: spend_ai_tokens tạo hàng ngày mới khi chưa có (SEC-22) ──
SELECT pg_temp.who('ab080000-0000-4000-8000-00000000000a'); SET ROLE authenticated;
SELECT public.spend_ai_tokens('coach', 1234, false);
SELECT public.spend_ai_tokens('coach', 6, false);
RESET ROLE;
DO $$ BEGIN
  ASSERT (SELECT tokens FROM ai_usage WHERE user_id = 'ab080000-0000-4000-8000-00000000000a' AND kind = 'coach' AND day = (now() AT TIME ZONE 'utc')::date) = 1240,
    'AB3 token ghi sau nửa đêm UTC (chưa có hàng ngày) bị mất';
  ASSERT (SELECT calls FROM ai_usage WHERE user_id = 'ab080000-0000-4000-8000-00000000000a' AND kind = 'coach') = 0, 'AB3b ghi token lại đếm thêm lượt gọi';
END $$;

-- ── AB4: claim_quest_reward cắt p_reason 500 ký tự (SEC-23) ──
SELECT pg_temp.who('ab080000-0000-4000-8000-00000000000b'); SET ROLE authenticated;
SELECT public.claim_quest_reward('d:' || current_date || ':meal', repeat('r', 100000));
RESET ROLE;
DO $$ BEGIN ASSERT (SELECT char_length(reason) FROM mascot_transactions WHERE user_id = 'ab080000-0000-4000-8000-00000000000b' AND ref_key LIKE 'd:%:meal') = 500, 'AB4 lý do 100.000 ký tự lưu nguyên'; END $$;

ROLLBACK;
\echo 'TẤT CẢ 4 KỊCH BẢN GIỚI HẠN LÕI ĐÚNG'
