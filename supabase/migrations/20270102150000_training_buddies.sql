-- ════════════════════════════════════════════════════════════════════════════
-- Training buddies: two people who agreed to see each other train.
--
-- No directory, no search, no free text: a buddy is added only with a one-time code
-- that its owner hands over (link or QR, valid 24 h). Sharing is off until each side turns it
-- on, per buddy, and weights are a separate switch. `buddy_live` keeps ONE row per person (the
-- current or latest workout), and only while somebody may see it: with no viewer the row is not
-- stored at all. Every table is closed (RLS forced, no policy, no grants); the app goes through
-- the `buddy_*` functions, which take the caller from `auth.uid()`.
-- Everything cascades from `auth.users`, so deleting an account removes it on both sides.
--
-- Bạn tập (Kiệt 02/01/2027): kết bạn bằng mã một lần, hai bên tự bật chia sẻ, thấy nhau đang
-- tập gì và tới đâu, cổ vũ bằng lời chọn sẵn. Không có chữ tự gõ nên không phải kiểm duyệt.
-- ════════════════════════════════════════════════════════════════════════════

CREATE TABLE public.buddy_invites (
  owner_id   uuid PRIMARY KEY REFERENCES auth.users(id) ON DELETE CASCADE,
  code       text NOT NULL UNIQUE,
  share_live boolean NOT NULL DEFAULT false,
  expires_at timestamptz NOT NULL
);

-- Hai dòng cho một cặp; dòng của ai do người đó quyết.
CREATE TABLE public.buddies (
  owner_id      uuid NOT NULL REFERENCES auth.users(id) ON DELETE CASCADE,
  friend_id     uuid NOT NULL REFERENCES auth.users(id) ON DELETE CASCADE,
  share_live    boolean NOT NULL DEFAULT false,   -- owner cho friend thấy buổi tập
  share_weights boolean NOT NULL DEFAULT false,   -- … kèm mức tạ và reps
  notify        boolean NOT NULL DEFAULT true,    -- owner muốn được báo khi friend bắt đầu
  created_at    timestamptz NOT NULL DEFAULT now(),
  PRIMARY KEY (owner_id, friend_id),
  CHECK (owner_id <> friend_id)
);
CREATE INDEX buddies_friend_idx ON public.buddies (friend_id);

CREATE TABLE public.buddy_live (
  user_id       uuid PRIMARY KEY REFERENCES auth.users(id) ON DELETE CASCADE,
  session_key   text NOT NULL CHECK (char_length(session_key) BETWEEN 1 AND 100),
  workout       text NOT NULL CHECK (char_length(workout) <= 80),
  exercise      text NOT NULL CHECK (char_length(exercise) <= 80),
  exercise_id   uuid,
  set_no        int NOT NULL CHECK (set_no BETWEEN 0 AND 100),
  set_of        int NOT NULL CHECK (set_of BETWEEN 0 AND 100),
  done          int NOT NULL CHECK (done BETWEEN 0 AND 500),
  total         int NOT NULL CHECK (total BETWEEN 0 AND 500),
  weight_kg     numeric CHECK (weight_kg BETWEEN 0 AND 1000),
  reps          text CHECK (char_length(reps) <= 12),
  -- Giây kể từ lúc bắt đầu của từng set đã xong: đủ để người kia tập theo nhịp buổi này.
  marks         int[] NOT NULL DEFAULT '{}' CHECK (cardinality(marks) <= 500),
  -- Các bài của buổi: [{"n": tên, "s": số set, "r": reps}]. Không có mức tạ, để người kia tập theo cùng buổi.
  plan          jsonb NOT NULL DEFAULT '[]' CHECK (jsonb_typeof(plan) = 'array' AND jsonb_array_length(plan) <= 40 AND octet_length(plan::text) <= 8000),
  started_at    timestamptz NOT NULL,
  updated_at    timestamptz NOT NULL DEFAULT now(),
  ended_at      timestamptz
);

CREATE TABLE public.buddy_cheers (
  id         bigint GENERATED ALWAYS AS IDENTITY PRIMARY KEY,
  from_id    uuid NOT NULL REFERENCES auth.users(id) ON DELETE CASCADE,
  to_id      uuid NOT NULL REFERENCES auth.users(id) ON DELETE CASCADE,
  kind       text NOT NULL CHECK (kind IN ('go', 'strong', 'almost')),
  created_at timestamptz NOT NULL DEFAULT now()
);
CREATE INDEX buddy_cheers_to_idx ON public.buddy_cheers (to_id, id);
CREATE INDEX buddy_cheers_from_idx ON public.buddy_cheers (from_id);

DO $$
DECLARE t text;
BEGIN
  FOREACH t IN ARRAY ARRAY['buddy_invites', 'buddies', 'buddy_live', 'buddy_cheers'] LOOP
    EXECUTE format('ALTER TABLE public.%I ENABLE ROW LEVEL SECURITY', t);
    EXECUTE format('ALTER TABLE public.%I FORCE ROW LEVEL SECURITY', t);
    EXECUTE format('REVOKE ALL ON public.%I FROM PUBLIC, anon, authenticated', t);
  END LOOP;
END $$;

CREATE FUNCTION public.buddy_me() RETURNS uuid
LANGUAGE plpgsql STABLE SECURITY DEFINER SET search_path = public AS $$
BEGIN
  IF auth.uid() IS NULL THEN RAISE EXCEPTION 'not signed in' USING ERRCODE = '42501'; END IF;
  RETURN auth.uid();
END $$;

/* ── kết bạn ── */
-- Mã mới thay mã cũ: mỗi người chỉ có một mã còn hiệu lực.
CREATE FUNCTION public.buddy_invite(p_share boolean) RETURNS text
LANGUAGE plpgsql SECURITY DEFINER SET search_path = public AS $$
DECLARE
  me uuid := public.buddy_me();
  c  text := upper(substr(md5(gen_random_uuid()::text || gen_random_uuid()::text), 1, 12));
BEGIN
  INSERT INTO buddy_invites VALUES (me, c, coalesce(p_share, false), now() + interval '24 hours')
  ON CONFLICT (owner_id) DO UPDATE SET code = EXCLUDED.code, share_live = EXCLUDED.share_live, expires_at = EXCLUDED.expires_at;
  RETURN c;
END $$;

-- Tên người mời, để người nhận biết mình sắp kết bạn với ai. Mã sai hay hết hạn: NULL.
CREATE FUNCTION public.buddy_peek(p_code text) RETURNS jsonb
LANGUAGE plpgsql STABLE SECURITY DEFINER SET search_path = public AS $$
DECLARE me uuid := public.buddy_me();
BEGIN
  RETURN (SELECT jsonb_build_object('name', coalesce(pr.name, ''), 'mine', i.owner_id = me)
            FROM buddy_invites i LEFT JOIN profiles pr ON pr.user_id = i.owner_id
           WHERE i.code = upper(btrim(p_code)) AND i.expires_at > now());
END $$;

CREATE FUNCTION public.buddy_accept(p_code text, p_share boolean) RETURNS uuid
LANGUAGE plpgsql SECURITY DEFINER SET search_path = public AS $$
DECLARE
  me  uuid := public.buddy_me();
  inv buddy_invites;
BEGIN
  -- Khoá dòng: hai người cùng quét một mã thì chỉ một người được.
  SELECT * INTO inv FROM buddy_invites WHERE code = upper(btrim(p_code)) AND expires_at > now() FOR UPDATE;
  IF inv.owner_id IS NULL THEN RAISE EXCEPTION 'invite not found or expired' USING ERRCODE = 'P0002'; END IF;
  IF inv.owner_id = me THEN RAISE EXCEPTION 'this is your own invite' USING ERRCODE = '22023'; END IF;
  IF (SELECT max(n) FROM (SELECT count(*) n FROM buddies WHERE owner_id IN (me, inv.owner_id) GROUP BY owner_id) x) >= 20 THEN
    RAISE EXCEPTION 'too many buddies' USING ERRCODE = '54000';
  END IF;
  DELETE FROM buddy_invites WHERE owner_id = inv.owner_id;
  INSERT INTO buddies (owner_id, friend_id, share_live)
  VALUES (inv.owner_id, me, inv.share_live), (me, inv.owner_id, coalesce(p_share, false))
  ON CONFLICT (owner_id, friend_id) DO UPDATE SET share_live = buddies.share_live OR EXCLUDED.share_live;
  RETURN inv.owner_id;
END $$;

CREATE FUNCTION public.buddy_set(p_friend uuid, p_share boolean, p_weights boolean, p_notify boolean) RETURNS void
LANGUAGE plpgsql SECURITY DEFINER SET search_path = public AS $$
DECLARE me uuid := public.buddy_me();
BEGIN
  UPDATE buddies SET share_live = p_share, share_weights = p_share AND p_weights, notify = p_notify
   WHERE owner_id = me AND friend_id = p_friend;
  IF NOT FOUND THEN RAISE EXCEPTION 'not a buddy' USING ERRCODE = 'P0002'; END IF;
  -- Không còn ai được xem thì không giữ lại gì.
  DELETE FROM buddy_live WHERE user_id = me AND NOT EXISTS (SELECT 1 FROM buddies WHERE owner_id = me AND share_live);
END $$;

-- Bỏ bạn là bỏ cả hai chiều, ngay lập tức; muốn lại phải có mã mới.
CREATE FUNCTION public.buddy_remove(p_friend uuid) RETURNS void
LANGUAGE plpgsql SECURITY DEFINER SET search_path = public AS $$
DECLARE me uuid := public.buddy_me();
BEGIN
  DELETE FROM buddies WHERE (owner_id = me AND friend_id = p_friend) OR (owner_id = p_friend AND friend_id = me);
  DELETE FROM buddy_cheers WHERE (from_id = me AND to_id = p_friend) OR (from_id = p_friend AND to_id = me);
  DELETE FROM buddy_live l WHERE l.user_id IN (me, p_friend)
    AND NOT EXISTS (SELECT 1 FROM buddies b WHERE b.owner_id = l.user_id AND b.share_live);
END $$;

/* ── buổi tập ── */
-- Gửi trạng thái sau mỗi set. Trả về lời cổ vũ đang chờ: chúng tới đúng lúc nghỉ, không ngắt giữa set.
CREATE FUNCTION public.buddy_publish(
  p_session text, p_started timestamptz, p_workout text, p_exercise text, p_exercise_id uuid, p_set int, p_sets int,
  p_done int, p_total int, p_kg numeric, p_reps text, p_marks int[], p_plan jsonb, p_ended boolean
) RETURNS jsonb
LANGUAGE plpgsql SECURITY DEFINER SET search_path = public AS $$
DECLARE
  me      uuid := public.buddy_me();
  viewers int := (SELECT count(*) FROM buddies WHERE owner_id = me AND share_live);
  cheers  jsonb;
BEGIN
  IF viewers = 0 THEN
    DELETE FROM buddy_live WHERE user_id = me;
  ELSE
    INSERT INTO buddy_live VALUES (
      me, p_session, left(coalesce(p_workout, ''), 80), left(coalesce(p_exercise, ''), 80), p_exercise_id,
      p_set, p_sets, p_done, p_total, p_kg, left(p_reps, 12),
      coalesce(p_marks, '{}'), coalesce(p_plan, '[]'),
      -- Đồng hồ máy người dùng có thể lệch: giữ trong khoảng có nghĩa.
      greatest(least(p_started, now()), now() - interval '1 day'), now(), CASE WHEN p_ended THEN now() END)
    ON CONFLICT (user_id) DO UPDATE SET
      session_key = EXCLUDED.session_key, workout = EXCLUDED.workout, exercise = EXCLUDED.exercise,
      exercise_id = EXCLUDED.exercise_id, set_no = EXCLUDED.set_no, set_of = EXCLUDED.set_of, done = EXCLUDED.done,
      total = EXCLUDED.total, weight_kg = EXCLUDED.weight_kg, reps = EXCLUDED.reps,
      marks = EXCLUDED.marks, plan = EXCLUDED.plan, started_at = EXCLUDED.started_at, updated_at = now(), ended_at = EXCLUDED.ended_at;
  END IF;
  WITH taken AS (DELETE FROM buddy_cheers WHERE to_id = me RETURNING id, from_id, kind, created_at)
  SELECT jsonb_agg(jsonb_build_object('from', t.from_id, 'name', coalesce(pr.name, ''), 'kind', t.kind) ORDER BY t.id)
    INTO cheers FROM taken t LEFT JOIN profiles pr ON pr.user_id = t.from_id
   WHERE t.created_at > now() - interval '3 hours';
  RETURN jsonb_build_object('viewers', viewers, 'cheers', coalesce(cheers, '[]'::jsonb));
END $$;

-- "Tập riêng buổi này": xoá trạng thái đang có.
CREATE FUNCTION public.buddy_hide() RETURNS void
LANGUAGE sql SECURITY DEFINER SET search_path = public AS $$ DELETE FROM buddy_live WHERE user_id = public.buddy_me() $$;

CREATE FUNCTION public.buddy_cheer(p_friend uuid, p_kind text) RETURNS boolean
LANGUAGE plpgsql SECURITY DEFINER SET search_path = public AS $$
DECLARE me uuid := public.buddy_me();
BEGIN
  IF NOT EXISTS (SELECT 1 FROM buddies b JOIN buddy_live l ON l.user_id = b.owner_id
                  WHERE b.owner_id = p_friend AND b.friend_id = me AND b.share_live
                    AND l.ended_at IS NULL AND l.updated_at > now() - interval '45 minutes') THEN
    RAISE EXCEPTION 'not training now' USING ERRCODE = 'P0002';
  END IF;
  -- Một lời đang chờ là đủ; bấm nữa không dồn thành tràng.
  IF EXISTS (SELECT 1 FROM buddy_cheers WHERE from_id = me AND to_id = p_friend) THEN RETURN false; END IF;
  INSERT INTO buddy_cheers (from_id, to_id, kind) VALUES (me, p_friend, p_kind);
  RETURN true;
END $$;

CREATE FUNCTION public.buddy_list() RETURNS jsonb
LANGUAGE plpgsql STABLE SECURITY DEFINER SET search_path = public AS $$
DECLARE me uuid := public.buddy_me();
BEGIN
  RETURN coalesce((
    SELECT jsonb_agg(jsonb_build_object(
      'id', m.friend_id, 'name', coalesce(pr.name, ''),
      'share_live', m.share_live, 'share_weights', m.share_weights, 'notify', m.notify,
      'they_share', coalesce(t.share_live, false),
      'week', CASE WHEN t.share_live THEN (
        SELECT count(*) FROM workout_sessions w WHERE w.user_id = m.friend_id AND w.date_time > now() - interval '7 days') END,
      'live', CASE WHEN t.share_live AND l.user_id IS NOT NULL THEN jsonb_build_object(
        'session', l.session_key, 'workout', l.workout, 'exercise', l.exercise, 'exercise_id', l.exercise_id,
        'set', l.set_no, 'sets', l.set_of, 'done', l.done, 'total', l.total,
        'kg', CASE WHEN t.share_weights THEN l.weight_kg END, 'reps', CASE WHEN t.share_weights THEN l.reps END,
        'marks', to_jsonb(l.marks), 'plan', l.plan, 'started_at', l.started_at, 'updated_at', l.updated_at,
        'active', l.ended_at IS NULL AND l.updated_at > now() - interval '45 minutes') END)
      ORDER BY m.created_at, m.friend_id)
    FROM buddies m
    LEFT JOIN buddies t ON t.owner_id = m.friend_id AND t.friend_id = me
    LEFT JOIN buddy_live l ON l.user_id = m.friend_id
    LEFT JOIN profiles pr ON pr.user_id = m.friend_id
    WHERE m.owner_id = me), '[]'::jsonb);
END $$;

DO $$
DECLARE f regprocedure;
BEGIN
  FOR f IN SELECT oid::regprocedure FROM pg_proc WHERE pronamespace = 'public'::regnamespace AND proname LIKE 'buddy\_%' LOOP
    EXECUTE format('REVOKE ALL ON FUNCTION %s FROM PUBLIC, anon', f);
    EXECUTE format('GRANT EXECUTE ON FUNCTION %s TO authenticated, service_role', f);
  END LOOP;
END $$;
