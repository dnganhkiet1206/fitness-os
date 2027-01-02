-- Bạn tập (20270102150000_training_buddies). Một giao dịch rồi ROLLBACK.
--   B1 anon không gọi được hàm nào; người đăng nhập không đọc / ghi thẳng được bảng nào.
--   B2 mã: thấy tên người mời; mã của mình, mã sai, mã hết hạn, mã dùng rồi đều bị từ chối.
--   B3 mặc định không chia sẻ gì: bạn tập không thấy buổi tập, số buổi; máy chủ cũng không giữ.
--   B4 bật chia sẻ: thấy bài và set, KHÔNG thấy tạ; bật tạ mới thấy. Người lạ không thấy gì.
--   B5 cổ vũ: chỉ khi đang tập và được xem; không dồn; nhận một lần, đúng lúc gửi set.
--   B6 tắt chia sẻ / tập riêng / bỏ bạn: mất ngay, dòng buổi tập bị xoá khi không còn ai xem.
--   B7 xoá tài khoản: sạch cả hai phía.
\set ON_ERROR_STOP 1
BEGIN;
INSERT INTO auth.users (id) VALUES ('b0000000-0000-4000-8000-0000000000a1'), ('b0000000-0000-4000-8000-0000000000a2'), ('b0000000-0000-4000-8000-0000000000a3');
INSERT INTO profiles (user_id, name) VALUES ('b0000000-0000-4000-8000-0000000000a1', 'An'), ('b0000000-0000-4000-8000-0000000000a2', 'Minh'), ('b0000000-0000-4000-8000-0000000000a3', 'Lạ')
  ON CONFLICT (user_id) DO UPDATE SET name = excluded.name;
CREATE FUNCTION pg_temp.who(n text) RETURNS void LANGUAGE sql AS $$ SELECT set_config('request.jwt.claim.sub', 'b0000000-0000-4000-8000-0000000000' || n, false), set_config('request.jwt.claim.role', 'authenticated', false) $$;
CREATE FUNCTION pg_temp.anon() RETURNS void LANGUAGE sql AS $$ SELECT set_config('request.jwt.claim.sub', '', false), set_config('request.jwt.claim.role', 'anon', false) $$;
CREATE FUNCTION pg_temp.err(q text) RETURNS text LANGUAGE plpgsql AS $$ BEGIN EXECUTE q; RETURN 'ok'; EXCEPTION WHEN others THEN RETURN SQLSTATE; END $$;
CREATE FUNCTION pg_temp.push(done int, ended boolean DEFAULT false) RETURNS jsonb LANGUAGE sql AS $$
  SELECT public.buddy_publish('2027-01-02:t1', now() - interval '10 minutes', 'Push A', 'Bench Press', NULL, done, 4, done, 12, 80, '6', ARRAY[60, 200], '[{"n": "Bench Press", "s": 4, "r": 6}]', ended) $$;
GRANT EXECUTE ON ALL FUNCTIONS IN SCHEMA pg_temp TO authenticated, anon;
CREATE TEMP TABLE codes (c text); GRANT ALL ON codes TO authenticated;

SELECT pg_temp.anon(); SET ROLE anon;
DO $$ DECLARE q text; BEGIN
  FOREACH q IN ARRAY ARRAY['SELECT buddy_list()', 'SELECT buddy_invite(true)', $q$SELECT buddy_peek('X')$q$, 'SELECT buddy_hide()', 'SELECT count(*) FROM buddies'] LOOP
    ASSERT pg_temp.err(q) = '42501', 'B1 anon: ' || q;
  END LOOP;
END $$;
RESET ROLE;

SELECT pg_temp.who('a1'); SET ROLE authenticated;
DO $$ DECLARE t text; c text; BEGIN
  FOREACH t IN ARRAY ARRAY['buddies', 'buddy_invites', 'buddy_live', 'buddy_cheers'] LOOP
    ASSERT pg_temp.err('SELECT 1 FROM ' || t) = '42501', 'B1 đọc thẳng ' || t;
    ASSERT pg_temp.err('DELETE FROM ' || t) = '42501', 'B1 xoá thẳng ' || t;
  END LOOP;
  c := buddy_invite(false); INSERT INTO codes VALUES (c);
  ASSERT c ~ '^[0-9A-F]{12}$', 'B2 dạng mã ' || c;
  ASSERT (buddy_peek(c)->>'mine')::boolean, 'B2 mã của mình';
  ASSERT pg_temp.err(format('SELECT buddy_accept(%L, true)', c)) = '22023', 'B2 tự nhận mã của mình';
END $$;
SELECT pg_temp.who('a2');
DO $$ DECLARE c text := (SELECT c FROM codes); BEGIN
  ASSERT buddy_peek(' ' || lower(c) || ' ')->>'name' = 'An', 'B2 tên người mời';
  ASSERT buddy_peek('ABCDEF123456') IS NULL, 'B2 mã sai';
  ASSERT pg_temp.err($q$SELECT buddy_accept('ABCDEF123456', true)$q$) = 'P0002', 'B2 nhận mã sai';
  PERFORM buddy_accept(c, false);
  ASSERT jsonb_array_length(buddy_list()) = 1 AND buddy_list()->0->>'name' = 'An', 'B2 đã là bạn';
END $$;
SELECT pg_temp.who('a3');
DO $$ BEGIN ASSERT pg_temp.err(format('SELECT buddy_accept(%L, true)', (SELECT c FROM codes))) = 'P0002', 'B2 mã dùng hai lần'; END $$;
RESET ROLE;
SELECT pg_temp.who('a1'); SELECT buddy_invite(false); UPDATE buddy_invites SET expires_at = now() - interval '1 second';
DO $$ DECLARE c text := (SELECT code FROM buddy_invites); BEGIN
  PERFORM pg_temp.who('a3');
  ASSERT buddy_peek(c) IS NULL AND pg_temp.err(format('SELECT buddy_accept(%L, true)', c)) = 'P0002', 'B2 mã hết hạn';
END $$;

INSERT INTO workout_sessions (user_id) VALUES ('b0000000-0000-4000-8000-0000000000a1');
SELECT pg_temp.who('a1');
DO $$ BEGIN
  ASSERT (pg_temp.push(1)->>'viewers')::int = 0 AND NOT EXISTS (SELECT 1 FROM buddy_live), 'B3 không ai xem thì không lưu';
  PERFORM pg_temp.who('a2');
  ASSERT buddy_list()->0->'live' = 'null' AND buddy_list()->0->'week' = 'null', 'B3 mặc định kín';
  ASSERT pg_temp.err($q$SELECT buddy_cheer('b0000000-0000-4000-8000-0000000000a1', 'go')$q$) = 'P0002', 'B5 cổ vũ khi không được xem';

  PERFORM pg_temp.who('a1');
  PERFORM buddy_set('b0000000-0000-4000-8000-0000000000a2', true, false, true);
  ASSERT (pg_temp.push(2)->>'viewers')::int = 1, 'B4 có người xem';
  PERFORM pg_temp.who('a2');
  ASSERT buddy_list()->0->'live'->>'exercise' = 'Bench Press' AND (buddy_list()->0->'live'->>'active')::boolean
     AND buddy_list()->0->'live'->'marks' = '[60, 200]' AND buddy_list()->0->'live'->'plan'->0->>'n' = 'Bench Press' AND (buddy_list()->0->>'week')::int = 1, 'B4 thấy buổi tập: ' || buddy_list();
  ASSERT buddy_list()->0->'live'->'kg' = 'null' AND buddy_list()->0->'live'->'reps' = 'null', 'B4 lộ mức tạ';
  PERFORM pg_temp.who('a1');
  PERFORM buddy_set('b0000000-0000-4000-8000-0000000000a2', true, true, true);
  PERFORM pg_temp.who('a2');
  ASSERT (buddy_list()->0->'live'->>'kg')::numeric = 80, 'B4 bật tạ thì thấy';
  PERFORM pg_temp.who('a3');
  ASSERT buddy_list() = '[]', 'B4 người lạ';
  ASSERT pg_temp.err($q$SELECT buddy_cheer('b0000000-0000-4000-8000-0000000000a1', 'go')$q$) = 'P0002', 'B5 người lạ cổ vũ';
  ASSERT pg_temp.err($q$SELECT buddy_set('b0000000-0000-4000-8000-0000000000a1', true, true, true)$q$) = 'P0002', 'B4 người lạ tự thêm mình';

  PERFORM pg_temp.who('a2');
  ASSERT pg_temp.err($q$SELECT buddy_cheer('b0000000-0000-4000-8000-0000000000a1', 'chữ lạ')$q$) = '23514', 'B5 chỉ lời chọn sẵn';
  ASSERT buddy_cheer('b0000000-0000-4000-8000-0000000000a1', 'strong'), 'B5 gửi được';
  ASSERT NOT buddy_cheer('b0000000-0000-4000-8000-0000000000a1', 'go'), 'B5 không dồn';
  PERFORM pg_temp.who('a1');
  ASSERT pg_temp.push(3)->'cheers' = '[{"from": "b0000000-0000-4000-8000-0000000000a2", "kind": "strong", "name": "Minh"}]', 'B5 nhận lúc nghỉ';
  ASSERT pg_temp.push(4)->'cheers' = '[]', 'B5 chỉ một lần';
  PERFORM pg_temp.push(4, true);
  PERFORM pg_temp.who('a2');
  ASSERT NOT (buddy_list()->0->'live'->>'active')::boolean, 'B5 xong buổi thì thôi đang tập';
  ASSERT pg_temp.err($q$SELECT buddy_cheer('b0000000-0000-4000-8000-0000000000a1', 'go')$q$) = 'P0002', 'B5 cổ vũ sau khi xong';

  PERFORM pg_temp.who('a1');
  PERFORM buddy_set('b0000000-0000-4000-8000-0000000000a2', false, true, true);
  ASSERT NOT EXISTS (SELECT 1 FROM buddy_live) AND NOT (SELECT share_weights FROM buddies WHERE owner_id = auth.uid()), 'B6 tắt là xoá';
  PERFORM buddy_set('b0000000-0000-4000-8000-0000000000a2', true, false, true);
  PERFORM pg_temp.push(1); PERFORM buddy_hide();
  ASSERT NOT EXISTS (SELECT 1 FROM buddy_live), 'B6 tập riêng';
  PERFORM pg_temp.push(1);
  PERFORM pg_temp.who('a2');
  PERFORM buddy_remove('b0000000-0000-4000-8000-0000000000a1');
  ASSERT buddy_list() = '[]' AND NOT EXISTS (SELECT 1 FROM buddies) AND NOT EXISTS (SELECT 1 FROM buddy_live), 'B6 bỏ bạn';

  INSERT INTO buddies (owner_id, friend_id, share_live) VALUES
    ('b0000000-0000-4000-8000-0000000000a1', 'b0000000-0000-4000-8000-0000000000a2', true), ('b0000000-0000-4000-8000-0000000000a2', 'b0000000-0000-4000-8000-0000000000a1', true);
  PERFORM pg_temp.who('a1'); PERFORM pg_temp.push(1);
  DELETE FROM auth.users WHERE id = 'b0000000-0000-4000-8000-0000000000a1';
  ASSERT NOT EXISTS (SELECT 1 FROM buddies) AND NOT EXISTS (SELECT 1 FROM buddy_live), 'B7 xoá tài khoản';
END $$;
ROLLBACK;
\echo 'BẠN TẬP: B1–B7 xanh'
