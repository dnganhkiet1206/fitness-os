-- PR C: sổ biến động credits (ai_credit_movements / post_ai_credit_movement /
-- ai_credit_invariant_report). Một giao dịch rồi ROLLBACK.
\set ON_ERROR_STOP 1
BEGIN;
INSERT INTO auth.users (id) VALUES
  ('c3000000-0000-4000-8000-000000000001'),
  ('c3000000-0000-4000-8000-000000000002'),
  ('c3000000-0000-4000-8000-000000000003')
ON CONFLICT DO NOTHING;

CREATE OR REPLACE FUNCTION pg_temp.who(u text) RETURNS void LANGUAGE sql AS
  $$ SELECT set_config('request.jwt.claim.sub', u, false),
            set_config('request.jwt.claim.role', 'authenticated', false) $$;
CREATE OR REPLACE FUNCTION pg_temp.errcode(stmt text) RETURNS text LANGUAGE plpgsql AS
  $$ BEGIN EXECUTE stmt; RETURN 'ok'; EXCEPTION WHEN others THEN RETURN SQLSTATE; END $$;
GRANT EXECUTE ON ALL FUNCTIONS IN SCHEMA pg_temp TO authenticated, anon;

-- U1: cấp, chống trùng, xung đột, trừ quá số dư, quy tắc đối số.
DO $$
DECLARE r record; r2 record; u uuid := 'c3000000-0000-4000-8000-000000000001';
BEGIN
  SELECT * INTO r FROM public.post_ai_credit_movement(
    u, 'issuance', 50000, 'apple', 'tx-0001', NULL, NULL, 'pr-c-issue-000001');
  ASSERT r.status = 'posted' AND r.tokens_remaining = 50000, 'C1 issuance posts and credits';
  ASSERT (SELECT tokens_remaining = 50000 AND tokens_reserved = 0 FROM public.ai_credits WHERE user_id = u),
    'C1 balance row updated';
  ASSERT (SELECT balance_after = 50000 FROM public.ai_credit_movements WHERE id = r.movement_id),
    'C1 balance_after recorded';

  SELECT * INTO r2 FROM public.post_ai_credit_movement(
    u, 'issuance', 50000, 'apple', 'tx-0001', NULL, NULL, 'pr-c-issue-000001');
  ASSERT r2.status = 'duplicate' AND r2.movement_id = r.movement_id AND r2.tokens_remaining = 50000,
    'C2 identical replay is a duplicate and moves nothing';
  SELECT * INTO r2 FROM public.post_ai_credit_movement(
    u, 'issuance', 60000, 'apple', 'tx-0001', NULL, NULL, 'pr-c-issue-000001');
  ASSERT r2.status = 'conflict' AND r2.tokens_remaining = 50000, 'C3 same key, other amount = conflict';
  SELECT * INTO r2 FROM public.post_ai_credit_movement(
    u, 'issuance', 50000, 'apple', 'tx-0002', NULL, NULL, 'pr-c-issue-000001');
  ASSERT r2.status = 'conflict', 'C3 same key, other source_ref = conflict';
  ASSERT (SELECT count(*) = 1 FROM public.ai_credit_movements WHERE user_id = u), 'C3 no second row';

  SELECT * INTO r2 FROM public.post_ai_credit_movement(
    u, 'revoke', -60000, 'apple', 'tx-0001', 'refunded by store', NULL, 'pr-c-revoke-00001');
  ASSERT r2.status = 'insufficient' AND r2.tokens_remaining = 50000, 'C4 debit above balance refused';
  SELECT * INTO r2 FROM public.post_ai_credit_movement(
    u, 'revoke', -20000, 'apple', 'tx-0001', 'refunded by store', NULL, 'pr-c-revoke-00002');
  ASSERT r2.status = 'posted' AND r2.tokens_remaining = 30000, 'C4 revoke within balance';

  -- Quy tắc đối số: mỗi dòng phải ra 'invalid' và không đổi gì.
  ASSERT (SELECT status FROM public.post_ai_credit_movement(u, 'issuance', -5, 'system', NULL, NULL, NULL, 'pr-c-bad-0000001')) = 'invalid', 'C5 negative issuance';
  ASSERT (SELECT status FROM public.post_ai_credit_movement(u, 'expiry', 5, 'system', NULL, NULL, NULL, 'pr-c-bad-0000002')) = 'invalid', 'C5 positive expiry';
  ASSERT (SELECT status FROM public.post_ai_credit_movement(u, 'revoke', -5, 'admin', NULL, NULL, NULL, 'pr-c-bad-0000003')) = 'invalid', 'C5 revoke without reason';
  ASSERT (SELECT status FROM public.post_ai_credit_movement(u, 'adjustment', 5, 'admin', NULL, NULL, NULL, 'pr-c-bad-0000004')) = 'invalid', 'C5 adjustment without reason';
  ASSERT (SELECT status FROM public.post_ai_credit_movement(u, 'issuance', 5, 'apple', NULL, NULL, NULL, 'pr-c-bad-0000005')) = 'invalid', 'C5 apple without source_ref';
  ASSERT (SELECT status FROM public.post_ai_credit_movement(u, 'issuance', 0, 'system', NULL, NULL, NULL, 'pr-c-bad-0000006')) = 'invalid', 'C5 zero amount';
  ASSERT (SELECT status FROM public.post_ai_credit_movement(u, 'issuance', 5, 'system', NULL, NULL, NULL, 'short')) = 'invalid', 'C5 short key';
  ASSERT (SELECT status FROM public.post_ai_credit_movement(u, 'bonus', 5, 'system', NULL, NULL, NULL, 'pr-c-bad-0000007')) = 'invalid', 'C5 unknown type';
  ASSERT (SELECT status FROM public.post_ai_credit_movement(u, 'opening_balance', 5, 'admin', NULL, NULL, NULL, 'pr-c-bad-0000008')) = 'invalid', 'C5 opening outside migration';
  ASSERT (SELECT tokens_remaining = 30000 FROM public.ai_credits WHERE user_id = u), 'C5 invalid calls moved nothing';
END $$;

-- U2: bất biến qua một vòng giữ chỗ → settle (trừ) và giữ chỗ → release (trả lại).
INSERT INTO public.ai_usage (user_id, day, kind, calls) VALUES
  ('c3000000-0000-4000-8000-000000000001', (now() AT TIME ZONE 'utc')::date, 'ai-coach', 60)
ON CONFLICT (user_id, day, kind) DO UPDATE SET calls = EXCLUDED.calls;
DO $$
DECLARE r record; u uuid := 'c3000000-0000-4000-8000-000000000001';
BEGIN
  ASSERT NOT EXISTS (SELECT 1 FROM public.ai_credit_invariant_report(1000) WHERE user_id = u),
    'C6 balance explained after issuance + revoke';
  -- Một lượt coach vượt hạn mức giữ chỗ 32 768: nạp thêm cho đủ (30 000 + 40 000).
  ASSERT (SELECT status FROM public.post_ai_credit_movement(u, 'issuance', 40000, 'system', NULL, NULL, NULL, 'pr-c-issue-000002')) = 'posted',
    'C6 top-up';
  SELECT * INTO r FROM public.reserve_ai_operation(u, 'ai-coach', 'pr-c-reserve-0001', repeat('c', 64));
  ASSERT r.status = 'reserved' AND r.gate = 'overage', format('C6 overage reservation: %s / %s', r.status, r.gate);
  ASSERT NOT EXISTS (SELECT 1 FROM public.ai_credit_invariant_report(1000) WHERE user_id = u),
    'C6 invariant holds while held';
  ASSERT public.settle_ai_operation(r.reservation_id, u, 1234, 'prov') = 'settled', 'C6 settle';
  ASSERT (SELECT tokens_remaining = 70000 - 1234 AND tokens_reserved = 0 FROM public.ai_credits WHERE user_id = u), 'C6 charge applied';
  ASSERT NOT EXISTS (SELECT 1 FROM public.ai_credit_invariant_report(1000) WHERE user_id = u),
    'C6 invariant holds after settle';
  SELECT * INTO r FROM public.reserve_ai_operation(u, 'ai-coach', 'pr-c-reserve-0002', repeat('d', 64));
  ASSERT public.release_ai_operation(r.reservation_id, u, 'known_failed', 'test') = 'released', 'C6 release';
  ASSERT NOT EXISTS (SELECT 1 FROM public.ai_credit_invariant_report(1000) WHERE user_id = u),
    'C6 invariant holds after release';
END $$;

-- U3: số dư cũ không giải thích được → báo; opening phải khớp đúng, một lần, không đổi số dư.
SET ROLE service_role;
INSERT INTO public.ai_credits (user_id, tokens_remaining, tokens_reserved)
VALUES ('c3000000-0000-4000-8000-000000000002', 7000, 0)
ON CONFLICT (user_id) DO UPDATE SET tokens_remaining = 7000, tokens_reserved = 0;
RESET ROLE;
DO $$
DECLARE r record; u uuid := 'c3000000-0000-4000-8000-000000000002';
BEGIN
  ASSERT (SELECT needs_opening AND difference = 7000 FROM public.ai_credit_invariant_report(1000) WHERE user_id = u),
    'C7 legacy balance reported as needing an opening';
  ASSERT (SELECT status FROM public.post_ai_credit_movement(u, 'opening_balance', 6999, 'migration', NULL, NULL, 'pr-d', 'pr-c-open-0000001')) = 'opening_mismatch',
    'C7 opening must match the unexplained amount';
  SELECT * INTO r FROM public.post_ai_credit_movement(u, 'opening_balance', 7000, 'migration', NULL, NULL, 'pr-d', 'pr-c-open-0000002');
  ASSERT r.status = 'posted' AND r.tokens_remaining = 7000, 'C7 opening records without changing the balance';
  ASSERT (SELECT tokens_remaining = 7000 FROM public.ai_credits WHERE user_id = u), 'C7 balance unchanged';
  ASSERT NOT EXISTS (SELECT 1 FROM public.ai_credit_invariant_report(1000) WHERE user_id = u), 'C7 explained after opening';
  ASSERT (SELECT status FROM public.post_ai_credit_movement(u, 'opening_balance', 1, 'migration', NULL, NULL, 'pr-d', 'pr-c-open-0000003')) = 'opening_mismatch',
    'C7 only one opening, and never after other movements';
END $$;

-- U4: chỉ service role; client không đọc / ghi sổ, không gọi RPC.
DO $$ DECLARE f text; BEGIN
  FOREACH f IN ARRAY ARRAY[
    'public.post_ai_credit_movement(uuid,text,bigint,text,text,text,text,text)',
    'public.ai_credit_invariant_report(integer)',
    'public.ai_credit_expected_total(uuid)'] LOOP
    ASSERT NOT has_function_privilege('authenticated', f, 'EXECUTE'), format('C8 authenticated gọi được %s', f);
    ASSERT NOT has_function_privilege('anon', f, 'EXECUTE'), format('C8 anon gọi được %s', f);
  END LOOP;
  ASSERT NOT has_table_privilege('authenticated', 'public.ai_credit_movements', 'SELECT'), 'C8 client đọc được sổ biến động';
  ASSERT NOT has_table_privilege('service_role', 'public.ai_credit_movements', 'UPDATE'), 'C8 sổ biến động sửa được';
  ASSERT NOT has_table_privilege('service_role', 'public.ai_credit_movements', 'DELETE'), 'C8 sổ biến động xoá được';
END $$;
SELECT pg_temp.who('c3000000-0000-4000-8000-000000000003'); SET ROLE authenticated;
DO $$ BEGIN
  ASSERT pg_temp.errcode($q$SELECT * FROM public.post_ai_credit_movement('c3000000-0000-4000-8000-000000000003', 'issuance', 999999, 'system', NULL, NULL, NULL, 'pr-c-self-grant-01')$q$) = '42501',
    'C8 người dùng tự cấp credits được';
END $$;
RESET ROLE;
ROLLBACK;
