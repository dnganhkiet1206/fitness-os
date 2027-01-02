-- 02/01/2027 (#527): trần xu ngày trên 24 giờ trượt; xoá rồi tạo lại tài khoản không
-- nhận lại quà chào mừng và không làm mới lượt AI hôm nay. Một giao dịch rồi ROLLBACK.
\set ON_ERROR_STOP 1
BEGIN;
CREATE OR REPLACE FUNCTION pg_temp.who(u text) RETURNS void LANGUAGE sql AS $$ SELECT set_config('request.jwt.claim.sub', u, false), set_config('request.jwt.claim.role', 'authenticated', false) $$;
CREATE OR REPLACE FUNCTION pg_temp.errcode(stmt text) RETURNS text LANGUAGE plpgsql AS $$ BEGIN EXECUTE stmt; RETURN 'ok'; EXCEPTION WHEN others THEN RETURN SQLSTATE; END $$;
GRANT EXECUTE ON ALL FUNCTIONS IN SCHEMA pg_temp TO authenticated;

-- ── R1: trần 800 xu tính trên 24 giờ gần nhất, không reset lúc 0h UTC ──
INSERT INTO auth.users (id) VALUES ('ad000000-0000-4000-8000-000000000001');
SET ROLE service_role;
-- 790 xu cách đây 25 giờ: đã ra khỏi cửa sổ
INSERT INTO mascot_transactions (user_id, amount, reason, ref_key, created_at)
  VALUES ('ad000000-0000-4000-8000-000000000001', 790, 'thử', 'seed:r1-old', now() - interval '25 hours');
RESET ROLE;
SELECT pg_temp.who('ad000000-0000-4000-8000-000000000001'); SET ROLE authenticated;
DO $$ BEGIN
  ASSERT pg_temp.errcode(format($q$SELECT public.claim_quest_reward(%L, 'thử')$q$, 'd:' || current_date || ':overload')) = 'ok',
    'R1 xu của hơn 24 giờ trước vẫn bị tính vào trần';
END $$;
RESET ROLE;
SET ROLE service_role;
-- 775 xu một giây trước nửa đêm UTC vừa qua: hôm qua theo ngày UTC, nhưng vẫn trong 24 giờ
INSERT INTO mascot_transactions (user_id, amount, reason, ref_key, created_at)
  VALUES ('ad000000-0000-4000-8000-000000000001', 775, 'thử', 'seed:r1-new', date_trunc('day', now()) - interval '1 second');
RESET ROLE;
SELECT pg_temp.who('ad000000-0000-4000-8000-000000000001'); SET ROLE authenticated;
DO $$ BEGIN
  ASSERT pg_temp.errcode(format($q$SELECT public.claim_quest_reward(%L, 'thử')$q$, 'd:' || current_date || ':meal')) = 'P0001',
    'R1 qua nửa đêm UTC là trần reset: 775 + 20 + 10 vượt 800 mà vẫn nhận được';
END $$;
RESET ROLE;

-- ── R2: xoá rồi tạo lại bằng cùng Apple ID: không quà chào mừng, lượt AI mang sang ──
INSERT INTO auth.users (id) VALUES ('ad000000-0000-4000-8000-000000000002');
INSERT INTO auth.identities (user_id, provider, provider_id) VALUES ('ad000000-0000-4000-8000-000000000002', 'apple', '001234.abcd');
INSERT INTO public.ai_usage (user_id, day, kind, calls)
  VALUES ('ad000000-0000-4000-8000-000000000002', (now() AT TIME ZONE 'UTC')::date, 'ai-coach', 7);
SET ROLE service_role;
DO $$ BEGIN
  ASSERT public.record_deleted_identity('ad000000-0000-4000-8000-000000000002') = 1, 'R2 không ghi dấu băm';
END $$;
RESET ROLE;
DO $$ BEGIN
  ASSERT NOT EXISTS (SELECT 1 FROM public.deleted_identity_hashes WHERE identity_hash LIKE '%001234%'), 'R2 lưu id rõ';
END $$;
DELETE FROM auth.users WHERE id = 'ad000000-0000-4000-8000-000000000002';
INSERT INTO auth.users (id) VALUES ('ad000000-0000-4000-8000-000000000003');
INSERT INTO auth.identities (user_id, provider, provider_id) VALUES ('ad000000-0000-4000-8000-000000000003', 'apple', '001234.abcd');
DO $$ BEGIN
  ASSERT (SELECT calls FROM public.ai_usage WHERE user_id = 'ad000000-0000-4000-8000-000000000003'
           AND day = (now() AT TIME ZONE 'UTC')::date AND kind = 'ai-coach') = 7, 'R2 lượt AI hôm nay không mang sang';
END $$;
SELECT pg_temp.who('ad000000-0000-4000-8000-000000000003'); SET ROLE authenticated;
DO $$ BEGIN
  ASSERT public.claim_quest_reward('welcome', 'thử') = 0, 'R2 tài khoản tạo lại nhận quà chào mừng lần hai';
END $$;
RESET ROLE;

-- ── R3: người mới (và email khác) vẫn nhận quà; email so không phân biệt hoa thường ──
INSERT INTO auth.users (id) VALUES ('ad000000-0000-4000-8000-000000000004');
INSERT INTO auth.identities (user_id, provider, provider_id, identity_data)
  VALUES ('ad000000-0000-4000-8000-000000000004', 'email', 'ad000000-0000-4000-8000-000000000004', '{"email":"Kiet@Example.com"}');
SET ROLE service_role;
SELECT public.record_deleted_identity('ad000000-0000-4000-8000-000000000004');
RESET ROLE;
DELETE FROM auth.users WHERE id = 'ad000000-0000-4000-8000-000000000004';
INSERT INTO auth.users (id) VALUES ('ad000000-0000-4000-8000-000000000005'), ('ad000000-0000-4000-8000-000000000006');
INSERT INTO auth.identities (user_id, provider, provider_id, identity_data) VALUES
  ('ad000000-0000-4000-8000-000000000005', 'email', 'ad000000-0000-4000-8000-000000000005', '{"email":"kiet@example.com "}'),
  ('ad000000-0000-4000-8000-000000000006', 'email', 'ad000000-0000-4000-8000-000000000006', '{"email":"someone@example.com"}');
DO $$ BEGIN
  ASSERT EXISTS (SELECT 1 FROM public.account_reentries WHERE user_id = 'ad000000-0000-4000-8000-000000000005'), 'R3 email tạo lại không bị nhận ra';
  ASSERT NOT EXISTS (SELECT 1 FROM public.account_reentries WHERE user_id = 'ad000000-0000-4000-8000-000000000006'), 'R3 người mới bị coi là tạo lại';
END $$;
SELECT pg_temp.who('ad000000-0000-4000-8000-000000000006'); SET ROLE authenticated;
DO $$ BEGIN
  ASSERT public.claim_quest_reward('welcome', 'thử') = 300, 'R3 người mới không nhận quà chào mừng';
END $$;
RESET ROLE;

-- ── R4: quá 30 ngày thì như người mới; người dùng thường không đọc / gọi được ──
UPDATE public.deleted_identity_hashes SET deleted_at = now() - interval '31 days';
INSERT INTO auth.users (id) VALUES ('ad000000-0000-4000-8000-000000000007');
INSERT INTO auth.identities (user_id, provider, provider_id) VALUES ('ad000000-0000-4000-8000-000000000007', 'apple', '001234.abcd');
DO $$ BEGIN
  ASSERT NOT EXISTS (SELECT 1 FROM public.account_reentries WHERE user_id = 'ad000000-0000-4000-8000-000000000007'), 'R4 dấu băm quá 30 ngày vẫn chặn';
END $$;
SELECT pg_temp.who('ad000000-0000-4000-8000-000000000007'); SET ROLE authenticated;
DO $$ BEGIN
  ASSERT pg_temp.errcode('SELECT * FROM public.deleted_identity_hashes') = '42501', 'R4 người dùng đọc được bảng dấu băm';
  ASSERT pg_temp.errcode($q$SELECT public.record_deleted_identity('ad000000-0000-4000-8000-000000000007')$q$) = '42501', 'R4 người dùng gọi được record_deleted_identity';
END $$;
RESET ROLE;

ROLLBACK;
\echo 'TRẦN XU 24 GIỜ TRƯỢT + TẠO LẠI TÀI KHOẢN: R1–R4 xanh'
