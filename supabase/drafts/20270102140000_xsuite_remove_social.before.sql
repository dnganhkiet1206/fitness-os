-- Chạy TRƯỚC bản nháp gỡ Cộng đồng: dữ liệu mẫu ở mọi phía, và số dòng của mọi bảng được giữ.
\set ON_ERROR_STOP 1
INSERT INTO auth.users (id, email) VALUES
  ('5a000000-0000-4000-8000-000000000001', 'boss@test'), ('5a000000-0000-4000-8000-000000000002', 'an@test'),
  ('5a000000-0000-4000-8000-000000000003', 'binh@test');
INSERT INTO app_roles (user_id, role) VALUES ('5a000000-0000-4000-8000-000000000001', 'admin');
INSERT INTO profiles (user_id, name) VALUES ('5a000000-0000-4000-8000-000000000001', 'Boss'), ('5a000000-0000-4000-8000-000000000002', 'An 100%_x')
  ON CONFLICT (user_id) DO UPDATE SET name = excluded.name;
DELETE FROM profiles WHERE user_id = '5a000000-0000-4000-8000-000000000003';
INSERT INTO community_profiles (user_id, handle, display_name) VALUES
  ('5a000000-0000-4000-8000-000000000002', 'an_test', 'An cũ'), ('5a000000-0000-4000-8000-000000000003', 'binh_test', 'Bình');
INSERT INTO community_follows (follower_id, followee_id) VALUES ('5a000000-0000-4000-8000-000000000002', '5a000000-0000-4000-8000-000000000003');
INSERT INTO dm_threads (user_a, user_b, started_by) VALUES ('5a000000-0000-4000-8000-000000000002', '5a000000-0000-4000-8000-000000000003', '5a000000-0000-4000-8000-000000000002');
SELECT moderation_log('5a000000-0000-4000-8000-000000000001', 'HIDE_POST', 'post', gen_random_uuid(), 'bài cũ');
SELECT moderation_log('5a000000-0000-4000-8000-000000000001', 'ROLE_CHANGE', 'user', '5a000000-0000-4000-8000-000000000002', 'thử');
SELECT moderation_log(NULL, 'ROLE_CHANGE', 'user', '5a000000-0000-4000-8000-000000000001', 'bootstrap');
INSERT INTO mascot_transactions (user_id, reason, amount, ref_key) VALUES ('5a000000-0000-4000-8000-000000000002', 'community_challenge', 50, 'cc:test');
INSERT INTO workout_templates (user_id, name, type) VALUES ('5a000000-0000-4000-8000-000000000002', 'Push A', 'community');

CREATE SCHEMA test_keep;
CREATE TABLE test_keep.counts (t text PRIMARY KEY, n bigint);
DO $$ DECLARE r record; BEGIN
  FOR r IN SELECT tablename t FROM pg_tables WHERE schemaname = 'public' AND tablename !~ '^(community|dm)_' LOOP
    EXECUTE format('INSERT INTO test_keep.counts SELECT %L, count(*) FROM public.%I', r.t, r.t);
  END LOOP;
END $$;
CREATE TABLE test_keep.fns AS SELECT p.oid::regprocedure::text f, p.proacl::text acl FROM pg_proc p WHERE pronamespace = 'public'::regnamespace;
