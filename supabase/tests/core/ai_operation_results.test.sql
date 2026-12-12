-- Lưu kết quả AI cho lượt gửi trùng (20261212130000): store / fetch / purge,
-- quyền, và xoá theo tài khoản. Một giao dịch rồi ROLLBACK.
\set ON_ERROR_STOP 1
BEGIN;
INSERT INTO auth.users (id) VALUES
  ('d4000000-0000-4000-8000-000000000001'),
  ('d4000000-0000-4000-8000-000000000002')
ON CONFLICT DO NOTHING;

CREATE OR REPLACE FUNCTION pg_temp.who(u text) RETURNS void LANGUAGE sql AS
  $$ SELECT set_config('request.jwt.claim.sub', u, false),
            set_config('request.jwt.claim.role', 'authenticated', false) $$;
CREATE OR REPLACE FUNCTION pg_temp.errcode(stmt text) RETURNS text LANGUAGE plpgsql AS
  $$ BEGIN EXECUTE stmt; RETURN 'ok'; EXCEPTION WHEN others THEN RETURN SQLSTATE; END $$;
GRANT EXECUTE ON ALL FUNCTIONS IN SCHEMA pg_temp TO authenticated, anon;

DO $$
DECLARE
  u uuid := 'd4000000-0000-4000-8000-000000000001';
  other uuid := 'd4000000-0000-4000-8000-000000000002';
  body bytea := ('\x' || repeat('ab', 40))::bytea;
  sha text := repeat('1', 64);
  r record; f record; held uuid; released uuid; coach uuid;
BEGIN
  -- Đủ credits cho vài lượt (một lượt một-lần giữ tối đa vài nghìn token).
  ASSERT (SELECT status FROM public.post_ai_credit_movement(u, 'issuance', 200000, 'system', NULL, NULL, NULL, 'r-issue-00000001')) = 'posted',
    'R0 top-up';

  SELECT * INTO r FROM public.reserve_ai_operation(u, 'ai-meal-suggest', 'r-meal-000000001', repeat('a', 64));
  ASSERT r.status = 'reserved', 'R0 reserve';

  -- R1: chưa có câu trả lời → không lưu; trùng lúc đang chạy → in_progress.
  ASSERT public.store_ai_operation_result(r.reservation_id, u, body, sha, 'k1') = 'not_answered',
    'R1 a reserved (unanswered) operation keeps nothing';
  SELECT * INTO f FROM public.fetch_ai_operation_result(u, r.reservation_id);
  ASSERT f.state = 'in_progress' AND f.body_ciphertext IS NULL, 'R1 duplicate while running = in_progress';

  -- R2: settled → lưu; lần hai không ghi đè; đọc lại đúng dữ liệu.
  ASSERT public.settle_ai_operation(r.reservation_id, u, 500, 'prov') = 'settled', 'R2 settle';
  ASSERT public.store_ai_operation_result(r.reservation_id, u, body, sha, 'k1') = 'stored', 'R2 stored';
  ASSERT public.store_ai_operation_result(r.reservation_id, u, ('\x' || repeat('cd', 40))::bytea, repeat('2', 64), 'k1') = 'exists',
    'R2 first write wins';
  SELECT * INTO f FROM public.fetch_ai_operation_result(u, r.reservation_id);
  ASSERT f.state = 'ready' AND f.body_ciphertext = body AND f.body_sha256 = sha AND f.key_id = 'k1',
    'R2 fetch returns the stored ciphertext unchanged';
  ASSERT (SELECT kind = 'ai-meal-suggest' AND expires_at <= created_at + interval '24 hours'
            AND expires_at > now() + interval '23 hours'
          FROM public.ai_operation_results WHERE reservation_id = r.reservation_id),
    'R2 kind copied from the reservation, kept 24 h';

  -- R3: người khác không lưu / đọc được kết quả của u.
  ASSERT public.store_ai_operation_result(r.reservation_id, other, body, sha, 'k1') = 'not_found', 'R3 other user cannot store';
  SELECT * INTO f FROM public.fetch_ai_operation_result(other, r.reservation_id);
  ASSERT f.state = 'gone' AND f.body_ciphertext IS NULL, 'R3 other user reads nothing';

  -- R4: uncertain cũng lưu được (nhà cung cấp đã trả lời); released thì không; ai-coach bị loại.
  SELECT reservation_id INTO held FROM public.reserve_ai_operation(u, 'scan-food', 'r-scan-000000001', repeat('b', 64));
  ASSERT public.release_ai_operation(held, u, 'uncertain', 'missing_usage') = 'uncertain', 'R4 hold uncertain';
  ASSERT public.store_ai_operation_result(held, u, body, sha, 'k1') = 'stored', 'R4 uncertain answer is kept';
  SELECT reservation_id INTO released FROM public.reserve_ai_operation(u, 'body-check', 'r-body-000000001', repeat('c', 64));
  ASSERT public.release_ai_operation(released, u, 'known_failed', 'test') = 'released', 'R4 release';
  ASSERT public.store_ai_operation_result(released, u, body, sha, 'k1') = 'not_answered', 'R4 released keeps nothing';
  SELECT * INTO f FROM public.fetch_ai_operation_result(u, released);
  ASSERT f.state = 'gone', 'R4 released duplicate = gone';
  SELECT reservation_id INTO coach FROM public.reserve_ai_operation(u, 'ai-coach', 'r-coach-00000001', repeat('d', 64));
  ASSERT public.settle_ai_operation(coach, u, 10, 'prov') = 'settled', 'R4 coach settle';
  ASSERT public.store_ai_operation_result(coach, u, body, sha, 'k1') = 'excluded_kind', 'R4 ai-coach is never kept (D4)';

  -- R5: đối số sai → invalid, không ghi gì.
  ASSERT public.store_ai_operation_result(held, u, '\x00'::bytea, sha, 'k1') = 'invalid', 'R5 ciphertext too short';
  ASSERT public.store_ai_operation_result(held, u, body, 'XYZ', 'k1') = 'invalid', 'R5 bad sha';
  ASSERT public.store_ai_operation_result(held, u, body, sha, 'bad id!') = 'invalid', 'R5 bad key id';
  ASSERT public.store_ai_operation_result(held, u, ('\x' || repeat('00', 98305))::bytea, sha, 'k1') = 'invalid', 'R5 oversize body';
  ASSERT (SELECT count(*) = 2 FROM public.ai_operation_results WHERE user_id = u), 'R5 nothing extra written';

  -- R6: hết hạn → gone, và purge chỉ xoá dòng hết hạn.
  UPDATE public.ai_operation_results SET created_at = now() - interval '25 hours', expires_at = now() - interval '1 hour'
   WHERE reservation_id = held;
  SELECT * INTO f FROM public.fetch_ai_operation_result(u, held);
  ASSERT f.state = 'gone', 'R6 expired result is gone';
  ASSERT public.purge_expired_ai_operation_results(100) = 1, 'R6 purge removes the expired row only';
  ASSERT (SELECT count(*) = 1 FROM public.ai_operation_results WHERE user_id = u), 'R6 unexpired row kept';
END $$;

-- R7: chỉ service role; client không đọc bảng, không gọi RPC.
DO $$ DECLARE f text; BEGIN
  FOREACH f IN ARRAY ARRAY[
    'public.store_ai_operation_result(uuid,uuid,bytea,text,text)',
    'public.fetch_ai_operation_result(uuid,uuid)',
    'public.purge_expired_ai_operation_results(integer)'] LOOP
    ASSERT NOT has_function_privilege('authenticated', f, 'EXECUTE'), format('R7 authenticated gọi được %s', f);
    ASSERT NOT has_function_privilege('anon', f, 'EXECUTE'), format('R7 anon gọi được %s', f);
  END LOOP;
  ASSERT NOT has_table_privilege('authenticated', 'public.ai_operation_results', 'SELECT'), 'R7 client đọc được kết quả';
  ASSERT NOT has_table_privilege('service_role', 'public.ai_operation_results', 'UPDATE'), 'R7 kết quả sửa được';
  ASSERT NOT has_table_privilege('service_role', 'public.ai_operation_results', 'DELETE'), 'R7 kết quả xoá tay được';
END $$;
SELECT pg_temp.who('d4000000-0000-4000-8000-000000000001'); SET ROLE authenticated;
DO $$ BEGIN
  ASSERT pg_temp.errcode($q$SELECT * FROM public.fetch_ai_operation_result('d4000000-0000-4000-8000-000000000001', gen_random_uuid())$q$) = '42501',
    'R7 người dùng gọi thẳng fetch được';
END $$;
RESET ROLE;

-- R8: xoá tài khoản thì kết quả đi theo (D5).
DO $$ BEGIN
  ASSERT (SELECT count(*) > 0 FROM public.ai_operation_results WHERE user_id = 'd4000000-0000-4000-8000-000000000001'), 'R8 has rows';
  DELETE FROM auth.users WHERE id = 'd4000000-0000-4000-8000-000000000001';
  ASSERT NOT EXISTS (SELECT 1 FROM public.ai_operation_results WHERE user_id = 'd4000000-0000-4000-8000-000000000001'),
    'R8 results cascade with the account';
END $$;
ROLLBACK;
