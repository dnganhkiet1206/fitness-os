-- Master Audit 28/11 SEC-07 + SEC-14 (`20261128120000_community_privacy_bounds.sql`).
-- Người dùng riêng; lệnh ghi và phép kiểm là HAI câu lệnh.
\set ON_ERROR_STOP 1
\set F '''bb070000-0000-4000-8000-0000000000f1'''
\set G '''bb070000-0000-4000-8000-0000000000a2'''
\set C '''bb070000-0000-4000-8000-0000000000c3'''
\set H '''bb070000-0000-4000-8000-0000000000d4'''
INSERT INTO auth.users VALUES (:F), (:G), (:C), (:H);
INSERT INTO community_profiles (user_id, handle, display_name) VALUES
  (:F, 'pb_f', 'F'), (:G, 'pb_g', 'G'), (:C, 'pb_c', 'C'), (:H, 'pb_h', 'H');

CREATE OR REPLACE FUNCTION pg_temp.who(u text) RETURNS void LANGUAGE sql AS $$ SELECT set_config('request.jwt.claim.sub', u, false), set_config('request.jwt.claim.role', 'authenticated', false) $$;
CREATE OR REPLACE FUNCTION pg_temp.errcode(stmt text) RETURNS text LANGUAGE plpgsql AS $$ BEGIN EXECUTE stmt; RETURN 'ok'; EXCEPTION WHEN others THEN RETURN SQLSTATE; END $$;
GRANT EXECUTE ON ALL FUNCTIONS IN SCHEMA pg_temp TO authenticated, anon;

-- F chặn G.
SELECT pg_temp.who(:F); SET ROLE authenticated; INSERT INTO community_blocks (blocked_id) VALUES ('bb070000-0000-4000-8000-0000000000a2'); RESET ROLE;

-- ── PB1–PB3: người ngoài C không hỏi được quan hệ F–G ──
DO $$ BEGIN
  ASSERT NOT has_function_privilege('anon', 'public.community_blocked_with(uuid)', 'EXECUTE'), 'PB1 anon gọi được community_blocked_with';
  ASSERT (SELECT NOT prosecdef FROM pg_proc WHERE oid = 'public.community_blocked_between(uuid,uuid)'::regprocedure), 'PB1b community_blocked_between còn là SECURITY DEFINER';
  -- đối chứng: dưới vai chủ (hàm nội bộ) vẫn thấy dòng chặn
  ASSERT public.community_blocked_between('bb070000-0000-4000-8000-0000000000f1', 'bb070000-0000-4000-8000-0000000000a2'), 'PB1c hàm nội bộ không còn thấy F chặn G';
END $$;
SELECT pg_temp.who(:C); SET ROLE authenticated;
DO $$ BEGIN ASSERT NOT public.community_blocked_between('bb070000-0000-4000-8000-0000000000f1', 'bb070000-0000-4000-8000-0000000000a2'), 'PB2 người ngoài vẫn dò được ai chặn ai'; END $$;
DO $$ BEGIN ASSERT pg_temp.errcode($q$SELECT public.dm_can_message('bb070000-0000-4000-8000-0000000000f1', 'bb070000-0000-4000-8000-0000000000d4')$q$) = '42501', 'PB3 dm_can_message còn trả lời thay cho người khác'; END $$;
DO $$ BEGIN ASSERT pg_temp.errcode($q$SELECT dm_open('bb070000-0000-4000-8000-0000000000d4')$q$) = 'ok', 'PB3b dm_open (gọi dm_can_message bên trong) hỏng'; END $$;
RESET ROLE;

-- ── PB4–PB5: các bên vẫn thấy đúng (policy dùng community_blocked_with) ──
SELECT pg_temp.who(:G); SET ROLE authenticated;
DO $$ BEGIN ASSERT public.community_blocked_between('bb070000-0000-4000-8000-0000000000a2', 'bb070000-0000-4000-8000-0000000000f1'), 'PB4 người bị chặn không còn bị chặn (policy sẽ lộ bài)'; END $$;
DO $$ BEGIN ASSERT pg_temp.errcode($q$INSERT INTO community_follows (follower_id, followee_id) VALUES ('bb070000-0000-4000-8000-0000000000a2', 'bb070000-0000-4000-8000-0000000000f1')$q$) <> 'ok', 'PB5 người bị chặn vẫn theo dõi được'; END $$;
RESET ROLE;
SELECT pg_temp.who(:C); SET ROLE authenticated;
DO $$ BEGIN ASSERT pg_temp.errcode($q$INSERT INTO community_follows (follower_id, followee_id) VALUES ('bb070000-0000-4000-8000-0000000000c3', 'bb070000-0000-4000-8000-0000000000f1')$q$) = 'ok', 'PB5b người không liên quan không theo dõi được'; END $$;
RESET ROLE;

-- ── PB6–PB8: dm_send giới hạn workout (SEC-14) ──
SELECT pg_temp.who(:C); SET ROLE authenticated;
DO $$ BEGIN ASSERT pg_temp.errcode($q$SELECT dm_send(dm_open('bb070000-0000-4000-8000-0000000000d4'), '', jsonb_build_object('title', repeat('x', 5000)))$q$) = '22023', 'PB6 workout 5 KB vẫn lưu được'; END $$;
DO $$ BEGIN ASSERT pg_temp.errcode($q$SELECT dm_send(dm_open('bb070000-0000-4000-8000-0000000000d4'), '', '[1,2]'::jsonb)$q$) = '22023', 'PB7 workout không phải object vẫn lưu được'; END $$;
SELECT dm_send(dm_open('bb070000-0000-4000-8000-0000000000d4'), '', jsonb_build_object('title', repeat('t', 300), 'volume_kg', 1200, 'exercises', 4, 'pr', false, 'minutes', 45));
DO $$ BEGIN ASSERT (SELECT char_length(last_text) FROM dm_threads) = 140, 'PB8 tiêu đề workout vào last_text không cắt 140'; END $$;
RESET ROLE;

\echo 'TẤT CẢ 12 KỊCH BẢN RIÊNG TƯ + GIỚI HẠN TIN NHẮN ĐÚNG'
