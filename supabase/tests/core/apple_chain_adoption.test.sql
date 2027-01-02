-- 02/01/2027 (#527): xoá tài khoản rồi đăng ký lại bằng CÙNG Apple ID khôi phục được gói;
-- gói của tài khoản còn sống không bao giờ chuyển. Một giao dịch rồi ROLLBACK.
\set ON_ERROR_STOP 1
BEGIN;
CREATE OR REPLACE FUNCTION pg_temp.errcode(stmt text) RETURNS text LANGUAGE plpgsql AS $$ BEGIN EXECUTE stmt; RETURN 'ok'; EXCEPTION WHEN others THEN RETURN SQLSTATE; END $$;
CREATE OR REPLACE FUNCTION pg_temp.who(u text) RETURNS void LANGUAGE sql AS $$ SELECT set_config('request.jwt.claim.sub', u, false), set_config('request.jwt.claim.role', 'authenticated', false) $$;
GRANT EXECUTE ON ALL FUNCTIONS IN SCHEMA pg_temp TO authenticated;

-- OLD: Apple + email, có một chuỗi gói. LIVE: tài khoản còn sống có chuỗi gói khác.
INSERT INTO auth.users (id) VALUES
  ('ac000000-0000-4000-8000-000000000001'), ('ac000000-0000-4000-8000-000000000002'),
  ('ac000000-0000-4000-8000-000000000009');
INSERT INTO auth.identities (user_id, provider, provider_id, identity_data) VALUES
  ('ac000000-0000-4000-8000-000000000001', 'apple', '000111.old', '{}'),
  ('ac000000-0000-4000-8000-000000000001', 'email', 'ac000000-0000-4000-8000-000000000001', '{"email":"old@example.com"}'),
  ('ac000000-0000-4000-8000-000000000002', 'apple', '000222.live', '{}'),
  ('ac000000-0000-4000-8000-000000000009', 'email', 'ac000000-0000-4000-8000-000000000009', '{"email":"mail-only@example.com"}');
INSERT INTO public.apple_transaction_ownership (bundle_id, environment, original_transaction_id, user_id) VALUES
  ('com.ascnd.app', 'production', 'otid-old', 'ac000000-0000-4000-8000-000000000001'),
  ('com.ascnd.app', 'production', 'otid-live', 'ac000000-0000-4000-8000-000000000002'),
  ('com.ascnd.app', 'production', 'otid-mail', 'ac000000-0000-4000-8000-000000000009');

SET ROLE service_role;
SELECT public.record_deleted_identity('ac000000-0000-4000-8000-000000000001');
SELECT public.record_deleted_identity('ac000000-0000-4000-8000-000000000009');
RESET ROLE;
DO $$ BEGIN
  ASSERT (SELECT cardinality(deleted_owner_hashes) FROM public.apple_transaction_ownership WHERE original_transaction_id = 'otid-old') = 1,
    'A1 sổ giao dịch không giữ đúng một dấu băm Apple (email không được tính)';
  ASSERT (SELECT deleted_owner_hashes FROM public.apple_transaction_ownership WHERE original_transaction_id = 'otid-mail') IS NULL,
    'A1 tài khoản chỉ có email lại được gắn dấu băm vào sổ giao dịch';
END $$;
DELETE FROM auth.users WHERE id IN ('ac000000-0000-4000-8000-000000000001', 'ac000000-0000-4000-8000-000000000009');
DO $$ BEGIN
  ASSERT (SELECT user_id FROM public.apple_transaction_ownership WHERE original_transaction_id = 'otid-old') IS NULL, 'A1 chuỗi không còn chủ sau khi xoá';
END $$;

-- NEW: cùng Apple ID với OLD. STRANGER: Apple ID khác. MAIL2: cùng email với tài khoản chỉ có email.
INSERT INTO auth.users (id) VALUES
  ('ac000000-0000-4000-8000-000000000003'), ('ac000000-0000-4000-8000-000000000004'), ('ac000000-0000-4000-8000-000000000005');
INSERT INTO auth.identities (user_id, provider, provider_id, identity_data) VALUES
  ('ac000000-0000-4000-8000-000000000003', 'apple', '000111.old', '{}'),
  ('ac000000-0000-4000-8000-000000000004', 'apple', '000444.other', '{}'),
  ('ac000000-0000-4000-8000-000000000005', 'email', 'ac000000-0000-4000-8000-000000000005', '{"email":"old@example.com"}');

SET ROLE service_role;
DO $$ BEGIN
  -- A2: người lạ có mã giao dịch của OLD (mã giao dịch không phải bí mật) không lấy được
  ASSERT public.adopt_deleted_apple_chain('ac000000-0000-4000-8000-000000000004', 'ac000000-0000-4000-8000-000000000001',
    'com.ascnd.app', 'production', 'otid-old') = 'refused', 'A2 Apple ID khác lấy được gói của tài khoản đã xoá';
  -- A3: cùng email nhưng không cùng Apple ID cũng không lấy được
  ASSERT public.adopt_deleted_apple_chain('ac000000-0000-4000-8000-000000000005', 'ac000000-0000-4000-8000-000000000001',
    'com.ascnd.app', 'production', 'otid-old') = 'refused', 'A3 đăng ký lại bằng email lấy được gói Apple';
  -- A4: gói của tài khoản còn sống không bao giờ chuyển, kể cả khi người gọi là chính Apple ID cũ
  ASSERT public.adopt_deleted_apple_chain('ac000000-0000-4000-8000-000000000003', 'ac000000-0000-4000-8000-000000000002',
    'com.ascnd.app', 'production', 'otid-live') = 'refused', 'A4 gói của tài khoản còn sống bị chuyển';
  -- A5: mã trên giao dịch phải khớp một tài khoản đã xoá
  ASSERT public.adopt_deleted_apple_chain('ac000000-0000-4000-8000-000000000003', 'ac000000-0000-4000-8000-000000000003',
    'com.ascnd.app', 'production', 'otid-old') = 'refused', 'A5 mã trên giao dịch là tài khoản còn sống mà vẫn chuyển';
  ASSERT public.adopt_deleted_apple_chain('ac000000-0000-4000-8000-000000000003', 'ac000000-0000-4000-8000-000000000001',
    'com.ascnd.app', 'sandbox', 'otid-old') = 'refused', 'A5 chuỗi không có trong sổ mà vẫn chuyển';
  -- A6: cùng Apple ID thì chuyển, một lần; gọi lại là 'owned'
  ASSERT public.adopt_deleted_apple_chain('ac000000-0000-4000-8000-000000000003', 'ac000000-0000-4000-8000-000000000001',
    'com.ascnd.app', 'production', 'otid-old') = 'adopted', 'A6 cùng Apple ID không khôi phục được gói';
  ASSERT public.adopt_deleted_apple_chain('ac000000-0000-4000-8000-000000000003', 'ac000000-0000-4000-8000-000000000001',
    'com.ascnd.app', 'production', 'otid-old') = 'owned', 'A6 gọi lại không trả owned';
  ASSERT public.adopt_deleted_apple_chain('ac000000-0000-4000-8000-000000000004', 'ac000000-0000-4000-8000-000000000001',
    'com.ascnd.app', 'production', 'otid-old') = 'refused', 'A6 chuỗi đã có chủ mới vẫn chuyển tiếp được';
  -- A7: webhook tìm được chủ mới cho lần gia hạn mang mã cũ
  ASSERT public.apple_chain_owner('com.ascnd.app', 'production', 'otid-old') = 'ac000000-0000-4000-8000-000000000003',
    'A7 webhook không thấy chủ mới của chuỗi';
END $$;
RESET ROLE;
DO $$ BEGIN
  ASSERT (SELECT deleted_owner_hashes FROM public.apple_transaction_ownership WHERE original_transaction_id = 'otid-old') IS NULL,
    'A6 dấu băm còn trên sổ sau khi đã chuyển';
END $$;

-- A8: người dùng thường không gọi được
SELECT pg_temp.who('ac000000-0000-4000-8000-000000000004'); SET ROLE authenticated;
DO $$ BEGIN
  ASSERT pg_temp.errcode($q$SELECT public.adopt_deleted_apple_chain('ac000000-0000-4000-8000-000000000004', 'ac000000-0000-4000-8000-000000000001', 'com.ascnd.app', 'production', 'otid-live')$q$) = '42501',
    'A8 người dùng gọi được adopt_deleted_apple_chain';
  ASSERT pg_temp.errcode($q$SELECT public.apple_chain_owner('com.ascnd.app', 'production', 'otid-live')$q$) = '42501',
    'A8 người dùng gọi được apple_chain_owner';
END $$;
RESET ROLE;

ROLLBACK;
\echo 'CHUYỂN GÓI SAU KHI XOÁ (cùng Apple ID): A1–A8 xanh'
