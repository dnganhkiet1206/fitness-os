-- Vận hành cho admin (20261214130000_xsuite_admin_ops) — chạy THẬT trên cụm có MỌI migration
-- (cần cả sổ lượt AI của lõi lẫn `moderation_require` của Cộng đồng). Một giao dịch rồi ROLLBACK.
--   A1 người thường, moderator, anon gọi ba RPC → 42501.
--   A2 admin_user_ai: email, gói, số dư, dùng 7 ngày, 30 lần gọi mới nhất trước, cờ đã hoàn;
--      người lạ → P0002.
--   A3 hoàn lượt miễn phí: ai_usage giảm 1, không token, nhật ký REFUND_AI_CALL; hoàn lại lần hai
--      → already_refunded, không giảm nữa; lý do ngắn → 22023; id lạ → P0002; đang chạy hay đã
--      tự hoàn khi lỗi (released) → 55000.
--   A4 hoàn lượt trả phí đã tính tiền: có sổ lượt → token về, có movement refund, bất biến sổ giữ;
--      chưa có sổ lượt → chỉ hoàn lượt, tokens_skipped.
--   A5 giới hạn 20 lần / 24 giờ mỗi admin → 54000.
--   A6 admin_ops_health: số đếm đúng.
--   A7 bảng ai_admin_refunds: người thường không đọc được.
\set ON_ERROR_STOP 1
BEGIN;
\set ADM '''ad000000-0000-4000-8000-0000000000ad'''
\set MOD '''a0000000-0000-4000-8000-0000000000d0'''
\set U '''c0000000-0000-4000-8000-00000000000c'''
\set V '''c0000000-0000-4000-8000-00000000000d'''
INSERT INTO auth.users (id, email) VALUES (:ADM, 'admin@test'), (:MOD, 'mod@test'), (:U, 'u@test'), (:V, 'v@test');
INSERT INTO app_roles (user_id, role) VALUES (:ADM, 'admin'), (:MOD, 'moderator');

CREATE OR REPLACE FUNCTION pg_temp.who(u text) RETURNS void LANGUAGE sql AS $$ SELECT set_config('request.jwt.claim.sub', u, false), set_config('request.jwt.claim.role', 'authenticated', false) $$;
CREATE OR REPLACE FUNCTION pg_temp.anon() RETURNS void LANGUAGE sql AS $$ SELECT set_config('request.jwt.claim.sub', '', false), set_config('request.jwt.claim.role', 'anon', false) $$;
CREATE OR REPLACE FUNCTION pg_temp.errcode(stmt text) RETURNS text LANGUAGE plpgsql AS $$ BEGIN EXECUTE stmt; RETURN 'ok'; EXCEPTION WHEN others THEN RETURN SQLSTATE; END $$;
GRANT EXECUTE ON ALL FUNCTIONS IN SCHEMA pg_temp TO authenticated, anon;

-- Dữ liệu (chủ bảng): U gọi scan-food hôm nay 2 lần (1 settled, 1 released lỗi), 1 lần đang chạy;
-- U có một lần ai-coach trả phí đã tính 1000 token và đã có sổ lượt (issuance 5000).
-- V có một lần trả phí đã tính nhưng chưa có sổ lượt nào.
INSERT INTO ai_usage (user_id, day, kind, calls) VALUES
  (:U, (now() AT TIME ZONE 'utc')::date, 'scan-food', 3),
  (:U, (now() AT TIME ZONE 'utc')::date, 'ai-coach', 61),
  (:V, (now() AT TIME ZONE 'utc')::date, 'ai-coach', 61);
INSERT INTO ai_credit_reservations (id, user_id, idempotency_key, kind, gate, reserved_tokens, settled_tokens, charged_tokens, status, error_code, settled_at, released_at, payload_fingerprint) VALUES
  ('e0000000-0000-4000-8000-000000000001', :U, 'key-0000000000000001', 'scan-food', 'ok', 0, 500, 0, 'settled', NULL, now(), NULL, repeat('a', 64)),
  ('e0000000-0000-4000-8000-000000000002', :U, 'key-0000000000000002', 'scan-food', 'ok', 0, NULL, NULL, 'released', 'provider_error', NULL, now(), repeat('a', 64)),
  ('e0000000-0000-4000-8000-000000000003', :U, 'key-0000000000000003', 'scan-food', 'ok', 0, NULL, NULL, 'reserved', NULL, NULL, NULL, repeat('a', 64)),
  ('e0000000-0000-4000-8000-000000000004', :U, 'key-0000000000000004', 'ai-coach', 'overage', 32768, 1000, 1000, 'settled', NULL, now(), NULL, repeat('a', 64)),
  ('e0000000-0000-4000-8000-000000000005', :V, 'key-0000000000000005', 'ai-coach', 'overage', 32768, 1000, 1000, 'settled', NULL, now(), NULL, repeat('a', 64));
SELECT status AS grant_status FROM post_ai_credit_movement(:U, 'issuance', 5000, 'admin', NULL, 'test grant', 'test', 'issue-0000000000000001') \gset
-- Số dư sau khi lần ai-coach đã trừ 1000: 4000. Giữ bất biến: tổng movement − đã tính = số dư.
UPDATE ai_credits SET tokens_remaining = 4000 WHERE user_id = :U;
INSERT INTO ai_credits (user_id, tokens_remaining, tokens_reserved) VALUES (:V, 7000, 0);

-- A1
SELECT pg_temp.who('c0000000-0000-4000-8000-00000000000c') \gset
SET ROLE authenticated;
DO $$ DECLARE e text; BEGIN
  e := pg_temp.errcode($q$SELECT admin_user_ai('c0000000-0000-4000-8000-00000000000c')$q$);
  ASSERT e = '42501', format('A1 người thường tra cứu — cần 42501, được %s', e);
  e := pg_temp.errcode($q$SELECT admin_refund_ai_call('e0000000-0000-4000-8000-000000000001', 'tự hoàn')$q$);
  ASSERT e = '42501', format('A1 người thường tự hoàn — cần 42501, được %s', e);
  e := pg_temp.errcode($q$SELECT admin_ops_health()$q$);
  ASSERT e = '42501', format('A1 người thường xem tình trạng — cần 42501, được %s', e);
  e := pg_temp.errcode($q$SELECT count(*) FROM ai_admin_refunds$q$);
  ASSERT e = '42501', format('A7 người thường đọc bảng hoàn — cần 42501, được %s', e);
END $$;
RESET ROLE;
SELECT pg_temp.who('a0000000-0000-4000-8000-0000000000d0') \gset
SET ROLE authenticated;
DO $$ DECLARE e text; BEGIN
  e := pg_temp.errcode($q$SELECT admin_user_ai('c0000000-0000-4000-8000-00000000000c')$q$);
  ASSERT e = '42501', format('A1 moderator tra cứu — cần 42501, được %s', e);
  e := pg_temp.errcode($q$SELECT admin_refund_ai_call('e0000000-0000-4000-8000-000000000001', 'moderator hoàn')$q$);
  ASSERT e = '42501', format('A1 moderator hoàn — cần 42501, được %s', e);
  e := pg_temp.errcode($q$SELECT admin_ops_health()$q$);
  ASSERT e = '42501', format('A1 moderator xem tình trạng — cần 42501, được %s', e);
END $$;
RESET ROLE;
SELECT pg_temp.anon() \gset
SET ROLE anon;
DO $$ DECLARE e text; BEGIN
  e := pg_temp.errcode($q$SELECT admin_ops_health()$q$);
  ASSERT e = '42501', format('A1 anon xem tình trạng — cần 42501, được %s', e);
END $$;
RESET ROLE;

-- A2–A6 với admin
SELECT pg_temp.who('ad000000-0000-4000-8000-0000000000ad') \gset
SET ROLE authenticated;
DO $$
DECLARE
  r jsonb; e text; n int;
BEGIN
  -- A2
  r := admin_user_ai('c0000000-0000-4000-8000-00000000000c');
  ASSERT r->>'email' = 'u@test', 'A2 thiếu email';
  ASSERT r->'plan' = 'null'::jsonb, format('A2 chưa có gói phải là null: %s', r->'plan');
  ASSERT (r->'credits'->>'remaining')::bigint = 4000 AND (r->'credits'->>'ledger')::boolean, format('A2 số dư sai: %s', r->'credits');
  ASSERT jsonb_array_length(r->'usage') = 2, format('A2 dùng 7 ngày sai: %s', r->'usage');
  ASSERT jsonb_array_length(r->'operations') = 4, 'A2 phải có 4 lần gọi của U';
  ASSERT NOT (r->'operations'->0->>'refunded')::boolean, 'A2 chưa hoàn mà cờ đã bật';
  ASSERT r::text NOT LIKE '%payload%' AND r::text NOT LIKE '%idempotency%', 'A2 lộ trường nội bộ';
  e := pg_temp.errcode($q$SELECT admin_user_ai('c0000000-0000-4000-8000-0000000000ff')$q$);
  ASSERT e = 'P0002', format('A2 người lạ — cần P0002, được %s', e);

  -- A3
  e := pg_temp.errcode($q$SELECT admin_refund_ai_call('e0000000-0000-4000-8000-000000000002', 'x')$q$);
  ASSERT e = '22023', format('A3 lý do ngắn — cần 22023, được %s', e);
  e := pg_temp.errcode($q$SELECT admin_refund_ai_call('e0000000-0000-4000-8000-0000000000ff', 'không có')$q$);
  ASSERT e = 'P0002', format('A3 id lạ — cần P0002, được %s', e);
  e := pg_temp.errcode($q$SELECT admin_refund_ai_call('e0000000-0000-4000-8000-000000000003', 'đang chạy')$q$);
  ASSERT e = '55000', format('A3 đang chạy — cần 55000, được %s', e);
  e := pg_temp.errcode($q$SELECT admin_refund_ai_call('e0000000-0000-4000-8000-000000000002', 'đã tự hoàn khi lỗi')$q$);
  ASSERT e = '55000', format('A3 lần gọi hỏng đã tự hoàn — cần 55000, được %s', e);
  r := admin_refund_ai_call('e0000000-0000-4000-8000-000000000001', 'AI trả sai món, người dùng báo');
  ASSERT r = '{"status":"refunded","calls_refunded":1,"tokens_refunded":0,"tokens_skipped":false}'::jsonb, format('A3 kết quả sai: %s', r);
  r := admin_refund_ai_call('e0000000-0000-4000-8000-000000000001', 'bấm lại lần hai');
  ASSERT r->>'status' = 'already_refunded', format('A3 lần hai phải already_refunded: %s', r);
  r := admin_user_ai('c0000000-0000-4000-8000-00000000000c');
  SELECT count(*) INTO n FROM jsonb_array_elements(r->'operations') o WHERE (o->>'refunded')::boolean;
  ASSERT n = 1, 'A3 cờ đã hoàn phải bật đúng một lần gọi';
END $$;
RESET ROLE;
DO $$ BEGIN
  ASSERT (SELECT calls FROM ai_usage WHERE user_id = 'c0000000-0000-4000-8000-00000000000c' AND kind = 'scan-food') = 2,
    'A3 ai_usage phải giảm đúng một';
  ASSERT (SELECT count(*) FROM moderation_audit_log WHERE action = 'REFUND_AI_CALL'
           AND target_type = 'reservation' AND target_id = 'e0000000-0000-4000-8000-000000000001') = 1,
    'A3 phải có đúng một dòng nhật ký REFUND_AI_CALL';
END $$;

SELECT pg_temp.who('ad000000-0000-4000-8000-0000000000ad') \gset
SET ROLE authenticated;
DO $$
DECLARE r jsonb; e text;
BEGIN
  -- A4
  r := admin_refund_ai_call('e0000000-0000-4000-8000-000000000004', 'Koa trả lời cụt, hoàn lượt');
  ASSERT r = '{"status":"refunded","calls_refunded":1,"tokens_refunded":1000,"tokens_skipped":false}'::jsonb, format('A4 trả phí sai: %s', r);
  r := admin_refund_ai_call('e0000000-0000-4000-8000-000000000005', 'chưa có sổ lượt');
  ASSERT r = '{"status":"refunded","calls_refunded":1,"tokens_refunded":0,"tokens_skipped":true}'::jsonb, format('A4 chưa có sổ sai: %s', r);

  -- A6
  r := admin_ops_health();
  ASSERT (r->'users'->>'total')::int = 4, format('A6 tổng người dùng sai: %s', r->'users');
  ASSERT (r->'users'->>'ai_active_7d')::int = 2, format('A6 người dùng AI 7 ngày sai: %s', r->'users');
  ASSERT jsonb_array_length(r->'ai_today') = 2, format('A6 phải có 2 tính năng hôm nay: %s', r->'ai_today');
  ASSERT r->'ai_today'->1->>'kind' = 'scan-food' AND (r->'ai_today'->1->>'errors')::int = 1
     AND (r->'ai_today'->1->>'calls')::int = 2, format('A6 scan-food sai: %s', r->'ai_today'->1);
  ASSERT (r->>'refunds_7d')::int = 3, format('A6 số lần hoàn sai: %s', r->>'refunds_7d');
  ASSERT (r->>'ledger_mismatch')::int = 1, format('A6 V chưa có sổ lượt phải lệch: %s', r->>'ledger_mismatch');
END $$;
RESET ROLE;
DO $$ BEGIN
  ASSERT (SELECT tokens_remaining FROM ai_credits WHERE user_id = 'c0000000-0000-4000-8000-00000000000c') = 5000,
    'A4 token chưa về';
  ASSERT (SELECT count(*) FROM ai_credit_movements WHERE movement_type = 'refund' AND source = 'admin'
           AND source_ref = 'e0000000-0000-4000-8000-000000000004') = 1, 'A4 thiếu movement refund';
  ASSERT NOT EXISTS (SELECT 1 FROM ai_credit_invariant_report(100) WHERE user_id = 'c0000000-0000-4000-8000-00000000000c'),
    'A4 bất biến sổ lượt của U bị lệch';
  ASSERT (SELECT tokens_remaining FROM ai_credits WHERE user_id = 'c0000000-0000-4000-8000-00000000000d') = 7000,
    'A4 V chưa có sổ thì không được đổi số dư';
END $$;

-- A5: 17 lần hoàn giả của cùng admin trong 24 giờ (+3 thật = 20) → lần thứ 21 bị chặn.
INSERT INTO ai_credit_reservations (id, user_id, idempotency_key, kind, gate, reserved_tokens, settled_tokens, charged_tokens, status, settled_at, payload_fingerprint)
SELECT ('f0000000-0000-4000-8000-0000000000' || lpad(g::text, 2, '0'))::uuid, 'c0000000-0000-4000-8000-00000000000c',
       'bulk-' || lpad(g::text, 16, '0'), 'ai-log-parse', 'ok', 0, 0, 0, 'settled', now(), repeat('b', 64)
  FROM generate_series(1, 18) g;
INSERT INTO ai_admin_refunds (reservation_id, user_id, actor_id, reason, calls_refunded)
SELECT ('f0000000-0000-4000-8000-0000000000' || lpad(g::text, 2, '0'))::uuid, 'c0000000-0000-4000-8000-00000000000c',
       'ad000000-0000-4000-8000-0000000000ad', 'giả lập', 0
  FROM generate_series(1, 17) g;
SELECT pg_temp.who('ad000000-0000-4000-8000-0000000000ad') \gset
SET ROLE authenticated;
DO $$ DECLARE e text; BEGIN
  e := pg_temp.errcode($q$SELECT admin_refund_ai_call('f0000000-0000-4000-8000-000000000018', 'lần thứ 21')$q$);
  ASSERT e = '54000', format('A5 quá 20 lần / 24 giờ — cần 54000, được %s', e);
END $$;
RESET ROLE;

ROLLBACK;
\echo 'VẬN HÀNH ADMIN: A1–A7 xanh'
