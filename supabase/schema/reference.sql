-- ASCND — schema `public` tham chiếu (CHỈ ĐỂ ĐỌC, KHÔNG PHẢI MIGRATION, KHÔNG ÁP).
-- Reference dump of the public schema. READ ONLY: not a migration, never apply it.
-- Dựng từ 122 migration đã áp trên production, mới nhất: 20261218120000.
-- Sinh lại: bash supabase/schema/regenerate.sh

--
-- PostgreSQL database dump
--

SET statement_timeout = 0;
SET lock_timeout = 0;
SET idle_in_transaction_session_timeout = 0;
SET client_encoding = 'UTF8';
SET standard_conforming_strings = on;
SELECT pg_catalog.set_config('search_path', '', false);
SET check_function_bodies = false;
SET xmloption = content;
SET client_min_messages = warning;
SET row_security = off;

--
-- Name: public; Type: SCHEMA; Schema: -; Owner: -
--

CREATE SCHEMA public;

--
-- Name: admin_add_art(text, text, text[], text, text, text, integer); Type: FUNCTION; Schema: public; Owner: -
--

CREATE FUNCTION public.admin_add_art(p_kind text, p_style text, p_tags text[], p_path text, p_alt_en text, p_alt_vi text, p_sort integer DEFAULT 0) RETURNS uuid
    LANGUAGE plpgsql SECURITY DEFINER
    SET search_path TO 'public'
    AS $_$
DECLARE
  v_actor uuid := public.moderation_require(true);
  v_id uuid;
  v_found boolean;
BEGIN
  IF coalesce(btrim(p_path), '') = '' OR p_path LIKE '/%' OR p_path LIKE '%..%' THEN
    RAISE EXCEPTION 'invalid path' USING ERRCODE = '22023';
  END IF;
  -- Ảnh trỏ vào một tệp không có là một ô vỡ trên mọi bài chọn nó.
  IF to_regclass('storage.objects') IS NOT NULL THEN
    EXECUTE 'SELECT EXISTS (SELECT 1 FROM storage.objects WHERE bucket_id = $1 AND name = $2)'
      INTO v_found USING 'community-art', p_path;
    IF NOT v_found THEN
      RAISE EXCEPTION 'image file not uploaded' USING ERRCODE = '22023';
    END IF;
  END IF;
  INSERT INTO community_art (kind, style, tags, path, alt_en, alt_vi, sort)
  VALUES (p_kind, p_style, coalesce(p_tags, '{}'), p_path, coalesce(p_alt_en, ''), coalesce(p_alt_vi, ''), coalesce(p_sort, 0))
  RETURNING id INTO v_id;
  PERFORM public.moderation_log(v_actor, 'ADD_IMAGE', 'image', v_id, '',
                                jsonb_build_object('path', p_path, 'kind', p_kind, 'style', p_style));
  RETURN v_id;
END;
$_$;

--
-- Name: admin_ai_switches(); Type: FUNCTION; Schema: public; Owner: -
--

CREATE FUNCTION public.admin_ai_switches() RETURNS jsonb
    LANGUAGE plpgsql STABLE SECURITY DEFINER
    SET search_path TO 'public'
    AS $$
DECLARE
  v_actor uuid := public.moderation_require(true);
BEGIN
  RETURN (
    SELECT jsonb_agg(jsonb_build_object(
             'kind', k.kind,
             'enabled', coalesce(s.enabled, true),
             'reason', s.reason,
             'updated_at', s.updated_at) ORDER BY k.kind)
      FROM unnest(ARRAY['ai-coach', 'ai-coach-memory', 'ai-log-parse', 'ai-meal-suggest',
                        'ai-smart-nudges', 'ai-weekly-review', 'body-check', 'scan-food']) AS k(kind)
      LEFT JOIN ai_feature_switches s ON s.kind = k.kind);
END;
$$;

--
-- Name: admin_art(); Type: FUNCTION; Schema: public; Owner: -
--

CREATE FUNCTION public.admin_art() RETURNS jsonb
    LANGUAGE plpgsql STABLE SECURITY DEFINER
    SET search_path TO 'public'
    AS $$
DECLARE
  v_actor uuid := public.moderation_require(true);
BEGIN
  RETURN coalesce((SELECT jsonb_agg(jsonb_build_object(
      'id', a.id, 'kind', a.kind, 'style', a.style, 'tags', a.tags, 'path', a.path, 'alt_en', a.alt_en,
      'alt_vi', a.alt_vi, 'active', a.active, 'sort', a.sort, 'created_at', a.created_at,
      'used_by', (SELECT count(*) FROM community_posts p WHERE p.art_id = a.id))
      ORDER BY a.kind, a.style, a.sort)
    FROM community_art a), '[]'::jsonb);
END;
$$;

--
-- Name: admin_audit(integer, bigint, text); Type: FUNCTION; Schema: public; Owner: -
--

CREATE FUNCTION public.admin_audit(p_limit integer DEFAULT 100, p_before bigint DEFAULT NULL::bigint, p_action text DEFAULT NULL::text) RETURNS jsonb
    LANGUAGE plpgsql STABLE SECURITY DEFINER
    SET search_path TO 'public'
    AS $$
DECLARE
  v_actor uuid := public.moderation_require(true);
BEGIN
  RETURN coalesce((
    SELECT jsonb_agg(jsonb_build_object(
      'id', a.id, 'action', a.action, 'target_type', a.target_type, 'target_id', a.target_id, 'reason', a.reason,
      'metadata', a.metadata, 'actor_role', a.actor_role, 'created_at', a.created_at,
      'actor', (SELECT jsonb_build_object('user_id', cp.user_id, 'handle', cp.handle, 'display_name', cp.display_name)
                  FROM community_profiles cp WHERE cp.user_id = a.actor_id))
      ORDER BY a.id DESC)
    FROM (SELECT * FROM moderation_audit_log
           WHERE (p_before IS NULL OR id < p_before) AND (p_action IS NULL OR action = p_action)
           ORDER BY id DESC LIMIT greatest(1, least(coalesce(p_limit, 100), 500))) a), '[]'::jsonb);
END;
$$;

--
-- Name: admin_feedback_list(text, text, timestamp with time zone, uuid, integer); Type: FUNCTION; Schema: public; Owner: -
--

CREATE FUNCTION public.admin_feedback_list(p_status text DEFAULT 'new'::text, p_kind text DEFAULT NULL::text, p_before timestamp with time zone DEFAULT NULL::timestamp with time zone, p_before_id uuid DEFAULT NULL::uuid, p_limit integer DEFAULT 50) RETURNS jsonb
    LANGUAGE plpgsql STABLE SECURITY DEFINER
    SET search_path TO 'public'
    AS $$
DECLARE
  v_actor uuid := public.moderation_require(true);
  v_limit integer := greatest(0, least(coalesce(p_limit, 50), 100));
BEGIN
  IF p_status IS NULL OR p_status NOT IN ('new', 'in_progress', 'done', 'wontfix') THEN
    RAISE EXCEPTION 'invalid status' USING ERRCODE = '22023';
  END IF;
  IF p_kind IS NOT NULL AND p_kind NOT IN ('problem', 'idea', 'metric') THEN
    RAISE EXCEPTION 'invalid kind' USING ERRCODE = '22023';
  END IF;
  IF (p_before IS NULL) <> (p_before_id IS NULL) THEN
    RAISE EXCEPTION 'cursor needs both p_before and p_before_id' USING ERRCODE = '22023';
  END IF;

  RETURN jsonb_build_object(
    'counts', (
      SELECT jsonb_build_object(
        'new', count(*) FILTER (WHERE status = 'new'),
        'in_progress', count(*) FILTER (WHERE status = 'in_progress'),
        'done', count(*) FILTER (WHERE status = 'done'),
        'wontfix', count(*) FILTER (WHERE status = 'wontfix'))
      FROM app_feedback),
    'items', coalesce((
      SELECT jsonb_agg(public.feedback_row_json(f) ORDER BY f.created_at DESC, f.id DESC)
      FROM (
        SELECT * FROM app_feedback
         WHERE status = p_status
           AND (p_kind IS NULL OR kind = p_kind)
           AND (p_before IS NULL OR (created_at, id) < (p_before, p_before_id))
         ORDER BY created_at DESC, id DESC
         LIMIT v_limit) f), '[]'::jsonb));
END;
$$;

--
-- Name: admin_feedback_set(uuid, text, text); Type: FUNCTION; Schema: public; Owner: -
--

CREATE FUNCTION public.admin_feedback_set(p_id uuid, p_status text, p_note text DEFAULT NULL::text) RETURNS jsonb
    LANGUAGE plpgsql SECURITY DEFINER
    SET search_path TO 'public'
    AS $$
DECLARE
  v_actor uuid := public.moderation_require(true);
  v_old   public.app_feedback;
  v_new   public.app_feedback;
  v_note  text;
BEGIN
  IF p_status IS NULL OR p_status NOT IN ('new', 'in_progress', 'done', 'wontfix') THEN
    RAISE EXCEPTION 'invalid status' USING ERRCODE = '22023';
  END IF;

  SELECT * INTO v_old FROM app_feedback WHERE id = p_id FOR UPDATE;
  IF NOT FOUND THEN
    RAISE EXCEPTION 'feedback not found' USING ERRCODE = 'P0002';
  END IF;

  v_note := CASE WHEN p_note IS NULL THEN v_old.admin_note ELSE nullif(btrim(p_note), '') END;

  IF v_old.status = p_status AND v_old.admin_note IS NOT DISTINCT FROM v_note THEN
    RETURN public.feedback_row_json(v_old);
  END IF;

  UPDATE app_feedback
     SET status = p_status, admin_note = v_note, updated_at = now()
   WHERE id = p_id
  RETURNING * INTO v_new;

  PERFORM public.moderation_log(
    v_actor, 'FEEDBACK_UPDATE', 'feedback', p_id, '',
    jsonb_build_object(
      'from', v_old.status, 'to', p_status,
      'note_changed', v_old.admin_note IS DISTINCT FROM v_note));

  RETURN public.feedback_row_json(v_new);
END;
$$;

--
-- Name: admin_ops_health(); Type: FUNCTION; Schema: public; Owner: -
--

CREATE FUNCTION public.admin_ops_health() RETURNS jsonb
    LANGUAGE plpgsql STABLE SECURITY DEFINER
    SET search_path TO 'public'
    AS $$
DECLARE
  v_actor uuid := public.moderation_require(true);
  v_today date := (now() AT TIME ZONE 'utc')::date;
BEGIN
  RETURN jsonb_build_object(
    'generated_at', now(),
    'users', jsonb_build_object(
      'total', (SELECT count(*) FROM auth.users),
      'new_7d', (SELECT count(*) FROM auth.users u WHERE (to_jsonb(u)->>'created_at')::timestamptz > now() - interval '7 days'),
      'ai_active_7d', (SELECT count(DISTINCT user_id) FROM ai_usage WHERE day > v_today - 7)),
    'ai_today', coalesce((
      SELECT jsonb_agg(t.j ORDER BY t.kind)
        FROM (SELECT k.kind, jsonb_build_object(
                       'kind', k.kind,
                       'calls', coalesce((SELECT sum(u.calls) FROM ai_usage u
                                           WHERE u.day = v_today AND u.kind = k.kind), 0),
                       'settled', count(r.id) FILTER (WHERE r.status = 'settled'),
                       'released', count(r.id) FILTER (WHERE r.status = 'released'),
                       'uncertain', count(r.id) FILTER (WHERE r.status = 'uncertain'),
                       'errors', count(r.id) FILTER (WHERE r.error_code IS NOT NULL)) AS j
                FROM (SELECT DISTINCT kind FROM ai_usage WHERE day = v_today
                      UNION SELECT DISTINCT kind FROM ai_credit_reservations
                             WHERE created_at >= v_today::timestamp AT TIME ZONE 'utc') k
                LEFT JOIN ai_credit_reservations r
                  ON r.kind = k.kind AND r.created_at >= v_today::timestamp AT TIME ZONE 'utc'
               GROUP BY k.kind) t), '[]'::jsonb),
    'uncertain_open', (SELECT count(*) FROM ai_credit_reservations WHERE status = 'uncertain'),
    'stuck_reserved', (SELECT count(*) FROM ai_credit_reservations WHERE status = 'reserved' AND expires_at < now()),
    'ledger_mismatch', (SELECT count(*) FROM public.ai_credit_invariant_report(1000)),
    'feedback_new', (SELECT count(*) FROM app_feedback WHERE status = 'new'),
    'refunds_7d', (SELECT count(*) FROM ai_admin_refunds WHERE created_at > now() - interval '7 days'));
END;
$$;

--
-- Name: admin_refund_ai_call(uuid, text); Type: FUNCTION; Schema: public; Owner: -
--

CREATE FUNCTION public.admin_refund_ai_call(p_reservation uuid, p_reason text) RETURNS jsonb
    LANGUAGE plpgsql SECURITY DEFINER
    SET search_path TO 'public'
    AS $$
DECLARE
  v_actor uuid := public.moderation_require(true);
  v_reason text := btrim(coalesce(p_reason, ''));
  v_user uuid;
  r public.ai_credit_reservations%ROWTYPE;
  v_prev public.ai_admin_refunds%ROWTYPE;
  v_calls integer := 0;
  v_tokens bigint := 0;
  v_movement uuid;
  v_skipped boolean := false;
  m record;
BEGIN
  IF char_length(v_reason) NOT BETWEEN 3 AND 200 THEN
    RAISE EXCEPTION 'reason must be 3 to 200 characters' USING ERRCODE = '22023';
  END IF;

  SELECT user_id INTO v_user FROM ai_credit_reservations WHERE id = p_reservation;
  IF v_user IS NULL THEN
    RAISE EXCEPTION 'operation not found' USING ERRCODE = 'P0002';
  END IF;
  -- Same per-user lock `reserve_ai_operation` takes, so a refund never races a
  -- new call of that user over the same `ai_usage` row.
  PERFORM pg_advisory_xact_lock(hashtextextended(v_user::text, 0));
  SELECT * INTO r FROM ai_credit_reservations WHERE id = p_reservation FOR UPDATE;

  SELECT * INTO v_prev FROM ai_admin_refunds WHERE reservation_id = p_reservation;
  IF FOUND THEN
    RETURN jsonb_build_object('status', 'already_refunded',
      'calls_refunded', v_prev.calls_refunded, 'tokens_refunded', v_prev.tokens_refunded,
      'tokens_skipped', false);
  END IF;

  IF r.status = 'reserved' THEN
    RAISE EXCEPTION 'operation still running' USING ERRCODE = '55000';
  END IF;
  -- A known failure was already given back by `release_ai_operation` (call
  -- count and held tokens); refunding it again would pay twice.
  IF r.status = 'released' THEN
    RAISE EXCEPTION 'operation already given back when it failed' USING ERRCODE = '55000';
  END IF;

  IF (SELECT count(*) FROM ai_admin_refunds
       WHERE actor_id = v_actor AND created_at > now() - interval '24 hours') >= 20 THEN
    RAISE EXCEPTION 'refund limit reached (20 per 24 hours)' USING ERRCODE = '54000';
  END IF;

  UPDATE ai_usage SET calls = calls - 1
   WHERE user_id = r.user_id AND kind = r.kind
     AND day = (r.created_at AT TIME ZONE 'utc')::date
     AND calls > 0;
  GET DIAGNOSTICS v_calls = ROW_COUNT;

  -- Paid tokens only come back through the credit ledger. An account with a
  -- balance the ledger does not explain yet (no movement at all) is left for
  -- the opening-balance backfill: posting a refund first would make that
  -- backfill impossible, so the call count is refunded and the tokens are not.
  IF r.status = 'settled' AND r.charged_tokens > 0 THEN
    IF EXISTS (SELECT 1 FROM ai_credit_movements WHERE user_id = r.user_id) THEN
      SELECT * INTO m FROM public.post_ai_credit_movement(
        r.user_id, 'refund', r.charged_tokens, 'admin', r.id::text, v_reason, v_actor::text,
        'admin-refund:' || r.id::text);
      IF m.status IN ('posted', 'duplicate') THEN
        v_tokens := r.charged_tokens;
        v_movement := m.movement_id;
      ELSE
        RAISE EXCEPTION 'credit refund failed: %', m.status USING ERRCODE = '55000';
      END IF;
    ELSE
      v_skipped := true;
    END IF;
  END IF;

  INSERT INTO ai_admin_refunds (reservation_id, user_id, actor_id, reason, calls_refunded, tokens_refunded, movement_id)
  VALUES (r.id, r.user_id, v_actor, v_reason, v_calls, v_tokens, v_movement);

  PERFORM public.moderation_log(v_actor, 'REFUND_AI_CALL', 'reservation', r.id, v_reason,
    jsonb_build_object('user_id', r.user_id, 'kind', r.kind, 'status', r.status,
                       'calls', v_calls, 'tokens', v_tokens, 'tokens_skipped', v_skipped));

  RETURN jsonb_build_object('status', 'refunded', 'calls_refunded', v_calls,
    'tokens_refunded', v_tokens, 'tokens_skipped', v_skipped);
END;
$$;

--
-- Name: admin_reset_ai_usage(uuid, text, text); Type: FUNCTION; Schema: public; Owner: -
--

CREATE FUNCTION public.admin_reset_ai_usage(p_user uuid, p_kind text, p_reason text) RETURNS jsonb
    LANGUAGE plpgsql SECURITY DEFINER
    SET search_path TO 'public'
    AS $_$
DECLARE
  v_actor uuid := public.moderation_require(true);
  v_reason text := btrim(coalesce(p_reason, ''));
  v_kind text := nullif(btrim(coalesce(p_kind, '')), '');
  v_today date := (now() AT TIME ZONE 'utc')::date;
  v_calls bigint := 0;
  v_kinds jsonb := '[]'::jsonb;
  v_batch uuid := gen_random_uuid();
  u record;
BEGIN
  IF char_length(v_reason) NOT BETWEEN 3 AND 200 THEN
    RAISE EXCEPTION 'reason must be 3 to 200 characters' USING ERRCODE = '22023';
  END IF;
  IF v_kind IS NOT NULL AND v_kind !~ '^[a-z][a-z-]{1,39}$' THEN
    RAISE EXCEPTION 'invalid kind' USING ERRCODE = '22023';
  END IF;
  IF NOT EXISTS (SELECT 1 FROM auth.users WHERE id = p_user) THEN
    RAISE EXCEPTION 'user not found' USING ERRCODE = 'P0002';
  END IF;

  -- Same per-user lock `reserve_ai_operation` takes, so a reset never races a
  -- new call of that user over the same `ai_usage` row.
  PERFORM pg_advisory_xact_lock(hashtextextended(p_user::text, 0));

  IF (SELECT count(DISTINCT batch_id) FROM ai_admin_usage_resets
       WHERE actor_id = v_actor AND created_at > now() - interval '24 hours') >= 20 THEN
    RAISE EXCEPTION 'reset limit reached (20 per 24 hours)' USING ERRCODE = '54000';
  END IF;

  FOR u IN
    SELECT kind, calls FROM ai_usage
     WHERE user_id = p_user AND day = v_today AND calls > 0
       AND (v_kind IS NULL OR kind = v_kind)
     ORDER BY kind
     FOR UPDATE
  LOOP
    INSERT INTO ai_admin_usage_resets (batch_id, user_id, actor_id, day, kind, calls_before, reason)
    VALUES (v_batch, p_user, v_actor, v_today, u.kind, u.calls, v_reason);
    UPDATE ai_usage SET calls = 0 WHERE user_id = p_user AND day = v_today AND kind = u.kind;
    v_calls := v_calls + u.calls;
    v_kinds := v_kinds || jsonb_build_object('kind', u.kind, 'calls_before', u.calls);
  END LOOP;

  IF v_calls = 0 THEN
    RETURN jsonb_build_object('status', 'nothing_to_reset', 'day', v_today, 'calls_reset', 0, 'kinds', v_kinds);
  END IF;

  PERFORM public.moderation_log(v_actor, 'RESET_AI_USAGE', 'user', p_user, v_reason,
    jsonb_build_object('day', v_today, 'kind', v_kind, 'calls_reset', v_calls, 'kinds', v_kinds));

  RETURN jsonb_build_object('status', 'reset', 'day', v_today, 'calls_reset', v_calls, 'kinds', v_kinds);
END;
$_$;

--
-- Name: admin_set_ai_switch(text, boolean, text); Type: FUNCTION; Schema: public; Owner: -
--

CREATE FUNCTION public.admin_set_ai_switch(p_kind text, p_enabled boolean, p_reason text DEFAULT NULL::text) RETURNS jsonb
    LANGUAGE plpgsql SECURITY DEFINER
    SET search_path TO 'public'
    AS $$
DECLARE
  v_actor uuid := public.moderation_require(true);
  v_reason text := nullif(btrim(coalesce(p_reason, '')), '');
  v_was boolean;
BEGIN
  IF p_kind IS NULL OR p_kind NOT IN ('ai-coach', 'ai-coach-memory', 'ai-log-parse', 'ai-meal-suggest',
                                      'ai-smart-nudges', 'ai-weekly-review', 'body-check', 'scan-food') THEN
    RAISE EXCEPTION 'invalid kind' USING ERRCODE = '22023';
  END IF;
  IF p_enabled IS NULL THEN
    RAISE EXCEPTION 'invalid state' USING ERRCODE = '22023';
  END IF;
  IF NOT p_enabled AND (v_reason IS NULL OR char_length(v_reason) NOT BETWEEN 3 AND 200) THEN
    RAISE EXCEPTION 'reason must be 3 to 200 characters' USING ERRCODE = '22023';
  END IF;
  IF v_reason IS NOT NULL AND char_length(v_reason) > 200 THEN
    RAISE EXCEPTION 'reason must be 3 to 200 characters' USING ERRCODE = '22023';
  END IF;

  SELECT enabled INTO v_was FROM ai_feature_switches WHERE kind = p_kind FOR UPDATE;
  IF coalesce(v_was, true) IS DISTINCT FROM p_enabled THEN
    INSERT INTO ai_feature_switches (kind, enabled, reason, updated_by, updated_at)
    VALUES (p_kind, p_enabled, CASE WHEN p_enabled THEN NULL ELSE v_reason END, v_actor, now())
    ON CONFLICT (kind) DO UPDATE
      SET enabled = EXCLUDED.enabled, reason = EXCLUDED.reason,
          updated_by = EXCLUDED.updated_by, updated_at = EXCLUDED.updated_at;
    PERFORM public.moderation_log(v_actor, 'SET_AI_SWITCH', 'feature',
      md5('ai-feature:' || p_kind)::uuid, coalesce(v_reason, ''),
      jsonb_build_object('kind', p_kind, 'enabled', p_enabled));
  END IF;

  RETURN public.admin_ai_switches();
END;
$$;

--
-- Name: admin_set_art_active(uuid, boolean, text); Type: FUNCTION; Schema: public; Owner: -
--

CREATE FUNCTION public.admin_set_art_active(p_art uuid, p_active boolean, p_reason text) RETURNS void
    LANGUAGE plpgsql SECURITY DEFINER
    SET search_path TO 'public'
    AS $$
DECLARE
  v_actor uuid := public.moderation_require(true);
BEGIN
  IF p_active IS NULL THEN
    RAISE EXCEPTION 'p_active is required' USING ERRCODE = '22023';
  END IF;
  UPDATE community_art SET active = p_active WHERE id = p_art AND active <> p_active;
  IF NOT FOUND THEN
    IF EXISTS (SELECT 1 FROM community_art WHERE id = p_art) THEN
      RAISE EXCEPTION 'image already in that state' USING ERRCODE = '22023';
    END IF;
    RAISE EXCEPTION 'image not found' USING ERRCODE = 'P0002';
  END IF;
  PERFORM public.moderation_log(v_actor, CASE WHEN p_active THEN 'RESTORE_IMAGE' ELSE 'REMOVE_IMAGE' END,
                                'image', p_art, p_reason, '{}'::jsonb);
END;
$$;

--
-- Name: admin_set_role(uuid, text, text); Type: FUNCTION; Schema: public; Owner: -
--

CREATE FUNCTION public.admin_set_role(p_user uuid, p_role text, p_reason text) RETURNS void
    LANGUAGE plpgsql SECURITY DEFINER
    SET search_path TO 'public'
    AS $$
DECLARE
  v_actor uuid := public.moderation_require(true);
  v_from  text;
BEGIN
  IF p_role IS NULL OR p_role NOT IN ('user', 'moderator', 'admin') THEN
    RAISE EXCEPTION 'role must be user, moderator or admin' USING ERRCODE = '22023';
  END IF;
  IF p_user = v_actor THEN
    RAISE EXCEPTION 'you cannot change your own role' USING ERRCODE = '22023';
  END IF;
  IF NOT EXISTS (SELECT 1 FROM auth.users WHERE id = p_user) THEN
    RAISE EXCEPTION 'user not found' USING ERRCODE = 'P0002';
  END IF;
  -- Khoá cả bảng vai trò: hai admin hạ nhau cùng lúc không được để lại không ai.
  LOCK TABLE public.app_roles IN SHARE ROW EXCLUSIVE MODE;
  v_from := public.app_role_of(p_user);
  IF v_from = p_role THEN
    RAISE EXCEPTION 'user already has that role' USING ERRCODE = '22023';
  END IF;
  IF v_from = 'admin' AND (SELECT count(*) FROM public.app_roles WHERE role = 'admin') <= 1 THEN
    RAISE EXCEPTION 'cannot remove the last admin' USING ERRCODE = '22023';
  END IF;
  IF p_role = 'user' THEN
    DELETE FROM public.app_roles WHERE user_id = p_user;
  ELSE
    INSERT INTO public.app_roles (user_id, role, granted_by) VALUES (p_user, p_role, v_actor)
    ON CONFLICT (user_id) DO UPDATE SET role = EXCLUDED.role, granted_by = EXCLUDED.granted_by, granted_at = now();
  END IF;
  PERFORM public.moderation_log(v_actor, 'ROLE_CHANGE', 'user', p_user, p_reason,
                                jsonb_build_object('from', v_from, 'to', p_role));
END;
$$;

--
-- Name: admin_user(uuid); Type: FUNCTION; Schema: public; Owner: -
--

CREATE FUNCTION public.admin_user(p_user uuid) RETURNS jsonb
    LANGUAGE plpgsql STABLE SECURITY DEFINER
    SET search_path TO 'public'
    AS $$
DECLARE
  v_actor uuid := public.moderation_require(true);
BEGIN
  IF NOT EXISTS (SELECT 1 FROM auth.users WHERE id = p_user) THEN
    RAISE EXCEPTION 'user not found' USING ERRCODE = 'P0002';
  END IF;
  RETURN jsonb_build_object(
    'user_id', p_user,
    'email', (SELECT to_jsonb(u)->>'email' FROM auth.users u WHERE u.id = p_user),
    'role', public.app_role_of(p_user),
    'profile', (SELECT jsonb_build_object('handle', cp.handle, 'display_name', cp.display_name, 'bio', cp.bio)
                  FROM community_profiles cp WHERE cp.user_id = p_user),
    'posts', coalesce((SELECT jsonb_agg(jsonb_build_object(
               'id', p.id, 'kind', p.kind, 'caption', left(p.caption, 160), 'hidden', p.hidden,
               'removed', p.removed_at IS NOT NULL, 'created_at', p.created_at,
               'reports', (SELECT count(*) FROM community_reports r WHERE r.post_id = p.id))
               ORDER BY p.created_at DESC)
             FROM (SELECT * FROM community_posts WHERE author_id = p_user ORDER BY created_at DESC LIMIT 50) p), '[]'::jsonb),
    'reports_against', coalesce((SELECT jsonb_agg(jsonb_build_object(
               'id', r.id, 'reason', r.reason, 'status', r.status, 'created_at', r.created_at,
               'target_type', CASE WHEN r.post_id IS NOT NULL THEN 'post' ELSE 'comment' END,
               'target_id', coalesce(r.post_id, r.comment_id))
               ORDER BY r.created_at DESC)
             FROM community_reports r
             LEFT JOIN community_posts p ON p.id = r.post_id
             LEFT JOIN community_comments c ON c.id = r.comment_id
             WHERE coalesce(p.author_id, c.author_id) = p_user), '[]'::jsonb),
    'reports_filed', (SELECT count(*) FROM community_reports r WHERE r.reporter_id = p_user),
    'history', coalesce((SELECT jsonb_agg(jsonb_build_object('id', a.id, 'action', a.action, 'reason', a.reason,
               'target_type', a.target_type, 'target_id', a.target_id, 'created_at', a.created_at) ORDER BY a.id DESC)
             FROM moderation_audit_log a
             WHERE (a.target_type = 'user' AND a.target_id = p_user)
                OR (a.target_type = 'post' AND a.target_id IN (SELECT id FROM community_posts WHERE author_id = p_user))
                OR (a.target_type = 'comment' AND a.target_id IN (SELECT id FROM community_comments WHERE author_id = p_user))), '[]'::jsonb)
  );
END;
$$;

--
-- Name: admin_user_ai(uuid); Type: FUNCTION; Schema: public; Owner: -
--

CREATE FUNCTION public.admin_user_ai(p_user uuid) RETURNS jsonb
    LANGUAGE plpgsql STABLE SECURITY DEFINER
    SET search_path TO 'public'
    AS $$
DECLARE
  v_actor uuid := public.moderation_require(true);
  v_user jsonb;
BEGIN
  SELECT to_jsonb(u) INTO v_user FROM auth.users u WHERE u.id = p_user;
  IF v_user IS NULL THEN
    RAISE EXCEPTION 'user not found' USING ERRCODE = 'P0002';
  END IF;

  RETURN jsonb_build_object(
    'user_id', p_user,
    'email', v_user->>'email',
    'created_at', v_user->>'created_at',
    'last_sign_in_at', v_user->>'last_sign_in_at',
    'plan', (SELECT jsonb_build_object('tier', e.tier, 'store', e.store, 'expires_at', e.expires_at)
               FROM entitlements e WHERE e.user_id = p_user),
    'credits', jsonb_build_object(
      'remaining', coalesce((SELECT c.tokens_remaining FROM ai_credits c WHERE c.user_id = p_user), 0),
      'reserved', coalesce((SELECT c.tokens_reserved FROM ai_credits c WHERE c.user_id = p_user), 0),
      'ledger', EXISTS (SELECT 1 FROM ai_credit_movements m WHERE m.user_id = p_user)),
    'usage', coalesce((
      SELECT jsonb_agg(jsonb_build_object('day', u.day, 'kind', u.kind, 'calls', u.calls)
                       ORDER BY u.day DESC, u.kind)
        FROM ai_usage u
       WHERE u.user_id = p_user AND u.day > (now() AT TIME ZONE 'utc')::date - 7), '[]'::jsonb),
    'operations', coalesce((
      SELECT jsonb_agg(jsonb_build_object(
               'id', r.id, 'kind', r.kind, 'gate', r.gate, 'status', r.status,
               'error_code', r.error_code, 'charged_tokens', r.charged_tokens,
               'created_at', r.created_at,
               'refunded', EXISTS (SELECT 1 FROM ai_admin_refunds f WHERE f.reservation_id = r.id))
             ORDER BY r.created_at DESC, r.id DESC)
        FROM (SELECT * FROM ai_credit_reservations
               WHERE user_id = p_user
               ORDER BY created_at DESC, id DESC
               LIMIT 30) r), '[]'::jsonb));
END;
$$;

--
-- Name: admin_users(text, integer); Type: FUNCTION; Schema: public; Owner: -
--

CREATE FUNCTION public.admin_users(p_query text DEFAULT ''::text, p_limit integer DEFAULT 50) RETURNS jsonb
    LANGUAGE plpgsql STABLE SECURITY DEFINER
    SET search_path TO 'public'
    AS $$
DECLARE
  v_actor uuid := public.moderation_require(true);
  q text := '%' || replace(replace(replace(coalesce(btrim(p_query), ''), '\', '\\'), '%', '\%'), '_', '\_') || '%';
BEGIN
  RETURN coalesce((
    SELECT jsonb_agg(row ORDER BY row->>'handle' NULLS LAST)
    FROM (
      SELECT jsonb_build_object(
        'user_id', u.id,
        'email', to_jsonb(u)->>'email',
        'handle', cp.handle,
        'display_name', cp.display_name,
        'role', public.app_role_of(u.id),
        'posts', (SELECT count(*) FROM community_posts p WHERE p.author_id = u.id),
        'hidden_posts', (SELECT count(*) FROM community_posts p WHERE p.author_id = u.id AND p.hidden AND p.removed_at IS NULL),
        'removed_posts', (SELECT count(*) FROM community_posts p WHERE p.author_id = u.id AND p.removed_at IS NOT NULL),
        'open_reports_against', (SELECT count(*) FROM community_reports r
                                  LEFT JOIN community_posts p ON p.id = r.post_id
                                  LEFT JOIN community_comments c ON c.id = r.comment_id
                                  WHERE r.status = 'open' AND coalesce(p.author_id, c.author_id) = u.id),
        'reports_filed', (SELECT count(*) FROM community_reports r WHERE r.reporter_id = u.id)
      ) AS row
      FROM auth.users u
      LEFT JOIN community_profiles cp ON cp.user_id = u.id
      WHERE q = '%%'
         OR cp.handle ILIKE q OR cp.display_name ILIKE q OR (to_jsonb(u)->>'email') ILIKE q OR u.id::text = btrim(p_query)
      LIMIT greatest(1, least(coalesce(p_limit, 50), 200))
    ) s), '[]'::jsonb);
END;
$$;

--
-- Name: ai_credit_expected_total(uuid); Type: FUNCTION; Schema: public; Owner: -
--

CREATE FUNCTION public.ai_credit_expected_total(p_user_id uuid) RETURNS bigint
    LANGUAGE sql STABLE SECURITY DEFINER
    SET search_path TO 'public'
    AS $$
  SELECT COALESCE((SELECT sum(amount_tokens) FROM public.ai_credit_movements WHERE user_id = p_user_id), 0)
       - COALESCE((SELECT sum(charged_tokens) FROM public.ai_credit_reservations
                    WHERE user_id = p_user_id AND status = 'settled'), 0);
$$;

--
-- Name: ai_credit_invariant_report(integer); Type: FUNCTION; Schema: public; Owner: -
--

CREATE FUNCTION public.ai_credit_invariant_report(p_limit integer DEFAULT 100) RETURNS TABLE(user_id uuid, tokens_remaining bigint, tokens_reserved bigint, expected_total bigint, difference bigint, needs_opening boolean)
    LANGUAGE sql STABLE SECURITY DEFINER
    SET search_path TO 'public'
    AS $$
  SELECT c.user_id, c.tokens_remaining, c.tokens_reserved, e.total,
         c.tokens_remaining + c.tokens_reserved - e.total,
         NOT EXISTS (SELECT 1 FROM public.ai_credit_movements m WHERE m.user_id = c.user_id)
    FROM public.ai_credits c
   CROSS JOIN LATERAL (SELECT public.ai_credit_expected_total(c.user_id) AS total) e
   WHERE c.tokens_remaining + c.tokens_reserved <> e.total
   ORDER BY c.user_id
   LIMIT GREATEST(LEAST(COALESCE(p_limit, 100), 1000), 1);
$$;

--
-- Name: ai_feature_paused(text); Type: FUNCTION; Schema: public; Owner: -
--

CREATE FUNCTION public.ai_feature_paused(p_kind text) RETURNS boolean
    LANGUAGE sql STABLE SECURITY DEFINER
    SET search_path TO 'public'
    AS $$
  SELECT EXISTS (SELECT 1 FROM public.ai_feature_switches WHERE kind = p_kind AND NOT enabled)
$$;

--
-- Name: ai_gate(text); Type: FUNCTION; Schema: public; Owner: -
--

CREATE FUNCTION public.ai_gate(p_kind text) RETURNS text
    LANGUAGE plpgsql SECURITY DEFINER
    SET search_path TO 'public'
    AS $_$
DECLARE
  v_uid UUID := auth.uid();
  v_limit INTEGER;
  v_calls INTEGER;
  v_credit BIGINT;
BEGIN
  IF v_uid IS NULL THEN RETURN 'denied'; END IF;
  IF p_kind IS NULL OR p_kind !~ '^[a-z0-9-]{1,40}$' THEN RETURN 'denied'; END IF;

  v_limit := CASE p_kind
    WHEN 'ai-coach'         THEN 60
    WHEN 'scan-food'        THEN 40
    WHEN 'ai-meal-suggest'  THEN 30
    WHEN 'ai-smart-nudges'  THEN 30
    WHEN 'ai-weekly-review' THEN 10
    WHEN 'ai-coach-memory'  THEN 20
    ELSE 20
  END;

  INSERT INTO public.ai_usage (user_id, day, kind, calls)
  VALUES (v_uid, (now() AT TIME ZONE 'utc')::date, p_kind, 1)
  ON CONFLICT (user_id, day, kind)
  DO UPDATE SET calls = public.ai_usage.calls + 1
  RETURNING calls INTO v_calls;

  IF v_calls <= v_limit THEN
    RETURN 'ok';
  END IF;

  SELECT tokens_remaining INTO v_credit FROM public.ai_credits WHERE user_id = v_uid;
  IF COALESCE(v_credit, 0) > 0 THEN
    RETURN 'overage';
  END IF;

  RETURN 'denied';
END;
$_$;

--
-- Name: app_feedback_rate_limit(); Type: FUNCTION; Schema: public; Owner: -
--

CREATE FUNCTION public.app_feedback_rate_limit() RETURNS trigger
    LANGUAGE plpgsql SECURITY DEFINER
    SET search_path TO 'public'
    AS $$
BEGIN
  IF (SELECT count(*) FROM public.app_feedback
      WHERE user_id = NEW.user_id AND created_at > now() - interval '1 hour') >= 10 THEN
    RAISE EXCEPTION 'feedback rate limit: 10 per hour' USING ERRCODE = '54000';
  END IF;
  NEW.created_at := now();
  NEW.updated_at := now();
  RETURN NEW;
END;
$$;

--
-- Name: app_role_of(uuid); Type: FUNCTION; Schema: public; Owner: -
--

CREATE FUNCTION public.app_role_of(p_user uuid) RETURNS text
    LANGUAGE sql STABLE SECURITY DEFINER
    SET search_path TO 'public'
    AS $$
  SELECT coalesce((SELECT role FROM public.app_roles WHERE user_id = p_user), 'user')
$$;

--
-- Name: begin_ai_provider_attempt(uuid, uuid, uuid, integer, text, text); Type: FUNCTION; Schema: public; Owner: -
--

CREATE FUNCTION public.begin_ai_provider_attempt(p_attempt_id uuid, p_reservation_id uuid, p_user_id uuid, p_provider_slot integer, p_provider_label text, p_model text) RETURNS TABLE(status text, attempt_id uuid, attempt_number integer)
    LANGUAGE plpgsql SECURITY DEFINER
    SET search_path TO 'public'
    AS $$
DECLARE
  v_reservation public.ai_credit_reservations%ROWTYPE;
  v_existing public.ai_credit_provider_attempts%ROWTYPE;
  v_number INTEGER;
BEGIN
  IF p_attempt_id IS NULL OR p_reservation_id IS NULL OR p_user_id IS NULL
     OR p_provider_slot NOT BETWEEN 1 AND 3
     OR p_provider_label IS NULL OR char_length(p_provider_label) NOT BETWEEN 1 AND 64
     OR p_model IS NULL OR char_length(p_model) NOT BETWEEN 1 AND 200 THEN
    RETURN QUERY SELECT 'denied'::TEXT, NULL::UUID, NULL::INTEGER;
    RETURN;
  END IF;

  SELECT * INTO v_reservation
    FROM public.ai_credit_reservations
   WHERE id = p_reservation_id AND user_id = p_user_id
   FOR UPDATE;
  IF NOT FOUND OR v_reservation.status NOT IN ('reserved', 'uncertain') THEN
    RETURN QUERY SELECT 'denied'::TEXT, NULL::UUID, NULL::INTEGER;
    RETURN;
  END IF;

  SELECT * INTO v_existing
    FROM public.ai_credit_provider_attempts
   WHERE id = p_attempt_id
   FOR UPDATE;
  IF FOUND THEN
    IF v_existing.reservation_id = p_reservation_id
       AND v_existing.user_id = p_user_id
       AND v_existing.provider_slot = p_provider_slot
       AND v_existing.provider_label = p_provider_label
       AND v_existing.model = p_model THEN
      RETURN QUERY SELECT 'duplicate'::TEXT, v_existing.id, v_existing.attempt_number;
    ELSE
      RETURN QUERY SELECT 'conflict'::TEXT, v_existing.id, v_existing.attempt_number;
    END IF;
    RETURN;
  END IF;

  SELECT COALESCE(MAX(a.attempt_number), 0) + 1 INTO v_number
    FROM public.ai_credit_provider_attempts a
   WHERE a.reservation_id = p_reservation_id;

  INSERT INTO public.ai_credit_provider_attempts (
    id, reservation_id, user_id, attempt_number, provider_slot, provider_label, model
  ) VALUES (
    p_attempt_id, p_reservation_id, p_user_id, v_number,
    p_provider_slot, p_provider_label, p_model
  );
  RETURN QUERY SELECT 'created'::TEXT, p_attempt_id, v_number;
END;
$$;

--
-- Name: bootstrap_first_admin(text); Type: FUNCTION; Schema: public; Owner: -
--

CREATE FUNCTION public.bootstrap_first_admin(p_email text) RETURNS uuid
    LANGUAGE plpgsql SECURITY DEFINER
    SET search_path TO 'public'
    AS $$
DECLARE
  v_user uuid;
BEGIN
  IF EXISTS (SELECT 1 FROM public.app_roles WHERE role = 'admin') THEN
    RAISE EXCEPTION 'an admin already exists: use admin_set_role' USING ERRCODE = '42501';
  END IF;
  SELECT u.id INTO v_user FROM auth.users u WHERE lower(to_jsonb(u)->>'email') = lower(btrim(p_email));
  IF v_user IS NULL THEN
    RAISE EXCEPTION 'no user with that email' USING ERRCODE = 'P0002';
  END IF;
  INSERT INTO public.app_roles (user_id, role, granted_by) VALUES (v_user, 'admin', NULL);
  PERFORM public.moderation_log(NULL, 'ROLE_CHANGE', 'user', v_user, 'bootstrap',
                                jsonb_build_object('from', 'user', 'to', 'admin', 'via', 'bootstrap_first_admin'));
  RETURN v_user;
END;
$$;

--
-- Name: build_progress_payload(integer, boolean, boolean, uuid); Type: FUNCTION; Schema: public; Owner: -
--

CREATE FUNCTION public.build_progress_payload(p_weeks integer, p_weight boolean DEFAULT true, p_waist boolean DEFAULT false, p_lift_exercise_id uuid DEFAULT NULL::uuid) RETURNS jsonb
    LANGUAGE plpgsql STABLE SECURITY DEFINER
    SET search_path TO 'public'
    AS $$
DECLARE
  v_uid   uuid := auth.uid();
  v_to    date := current_date;
  v_from  date;
  v_w     jsonb;
  v_waist jsonb;
  v_lift  jsonb;
  v_name  text;
BEGIN
  IF v_uid IS NULL THEN
    RAISE EXCEPTION 'not signed in' USING ERRCODE = '42501';
  END IF;
  IF p_weeks IS NULL OR p_weeks NOT BETWEEN 1 AND 52 THEN
    RAISE EXCEPTION 'weeks out of range' USING ERRCODE = '22023';
  END IF;
  v_from := v_to - p_weeks * 7;

  -- Mỗi chuỗi: một điểm mỗi tuần (điểm CUỐI của tuần), tối đa `p_weeks` điểm
  -- — đủ cho một đường xu hướng nhỏ, không đủ để dựng lại nhật ký từng ngày.

  IF p_weight THEN
    WITH pts AS (
      SELECT date, weight_kg FROM public.weight_logs
      WHERE user_id = v_uid AND date > v_from AND date <= v_to
    ), wk AS (
      SELECT ((date - v_from - 1) / 7) AS b, (array_agg(weight_kg ORDER BY date DESC))[1] AS v
      FROM pts GROUP BY 1
    )
    SELECT CASE WHEN (SELECT count(*) FROM pts) >= 2 THEN jsonb_build_object(
      'start',  round((SELECT weight_kg FROM pts ORDER BY date ASC LIMIT 1)::numeric, 1),
      'end',    round((SELECT weight_kg FROM pts ORDER BY date DESC LIMIT 1)::numeric, 1),
      'series', (SELECT jsonb_agg(round(v::numeric, 1) ORDER BY b) FROM wk)
    ) END INTO v_w;
  END IF;

  IF p_waist THEN
    WITH pts AS (
      SELECT date, waist_cm FROM public.body_measurements
      WHERE user_id = v_uid AND waist_cm IS NOT NULL AND waist_cm > 0 AND date > v_from AND date <= v_to
    ), wk AS (
      SELECT ((date - v_from - 1) / 7) AS b, (array_agg(waist_cm ORDER BY date DESC))[1] AS v
      FROM pts GROUP BY 1
    )
    SELECT CASE WHEN (SELECT count(*) FROM pts) >= 2 THEN jsonb_build_object(
      'start',  round((SELECT waist_cm FROM pts ORDER BY date ASC LIMIT 1)::numeric, 1),
      'end',    round((SELECT waist_cm FROM pts ORDER BY date DESC LIMIT 1)::numeric, 1),
      'series', (SELECT jsonb_agg(round(v::numeric, 1) ORDER BY b) FROM wk)
    ) END INTO v_waist;
  END IF;

  -- Sức mạnh: set NẶNG NHẤT mỗi tuần của một bài, bỏ set khởi động — đúng
  -- luật `lib/personal-record.ts`. Chỉ bài người gọi đọc được (thư viện chung
  -- hoặc bài tự tạo của CHÍNH họ): tên bài tự tạo của người khác không lọt ra.
  IF p_lift_exercise_id IS NOT NULL THEN
    SELECT name INTO v_name FROM public.exercises
    WHERE id = p_lift_exercise_id AND (user_id IS NULL OR user_id = v_uid);
    IF v_name IS NOT NULL THEN
      WITH sets AS (
        SELECT (s.date_time AT TIME ZONE 'UTC')::date AS d, (e->>'weight')::numeric AS w
        FROM public.workout_sessions s, jsonb_array_elements(coalesce(s.sets, '[]'::jsonb)) AS e
        WHERE s.user_id = v_uid
          AND (s.date_time AT TIME ZONE 'UTC')::date > v_from
          AND e->>'exerciseId' = p_lift_exercise_id::text
          AND coalesce((e->>'warmup')::boolean, false) = false
          AND coalesce((e->>'weight')::numeric, 0) > 0
      ), wk AS (
        SELECT ((d - v_from - 1) / 7) AS b, max(w) AS v FROM sets GROUP BY 1
      )
      SELECT CASE WHEN (SELECT count(*) FROM wk) >= 2 THEN jsonb_build_object(
        'exerciseId', p_lift_exercise_id,
        'name',       v_name,
        'start',      (SELECT round(v, 1) FROM wk ORDER BY b ASC LIMIT 1),
        'end',        (SELECT round(v, 1) FROM wk ORDER BY b DESC LIMIT 1),
        'series',     (SELECT jsonb_agg(round(v, 1) ORDER BY b) FROM wk)
      ) END INTO v_lift;
    END IF;
  END IF;

  IF v_w IS NULL AND v_waist IS NULL AND v_lift IS NULL THEN
    RAISE EXCEPTION 'nothing to share' USING ERRCODE = '22023';
  END IF;

  RETURN jsonb_strip_nulls(jsonb_build_object(
    'weeks',  p_weeks,
    'from',   v_from,
    'to',     v_to,
    'weight', v_w,
    'waist',  v_waist,
    'lift',   v_lift
  ));
END;
$$;

--
-- Name: buy_and_wear_mascot_item(text, text[]); Type: FUNCTION; Schema: public; Owner: -
--

CREATE FUNCTION public.buy_and_wear_mascot_item(p_item_key text, p_unequip text[] DEFAULT '{}'::text[]) RETURNS integer
    LANGUAGE plpgsql SECURITY DEFINER
    SET search_path TO 'public'
    AS $$
DECLARE
  v_uid UUID := auth.uid();
  v_left INTEGER;
BEGIN
  v_left := public.buy_mascot_item(p_item_key);
  UPDATE public.mascot_inventory
     SET equipped = false
   WHERE user_id = v_uid
     AND item_key = ANY(COALESCE(p_unequip, '{}'))
     AND item_key <> p_item_key;
  RETURN v_left;
END;
$$;

--
-- Name: buy_mascot_item(text); Type: FUNCTION; Schema: public; Owner: -
--

CREATE FUNCTION public.buy_mascot_item(p_item_key text) RETURNS integer
    LANGUAGE plpgsql SECURITY DEFINER
    SET search_path TO 'public'
    AS $$
DECLARE
  v_uid UUID := auth.uid();
  v_price INTEGER;
  v_balance INTEGER;
BEGIN
  IF v_uid IS NULL THEN
    RAISE EXCEPTION 'not signed in';
  END IF;

  SELECT price INTO v_price FROM public.shop_prices WHERE item_key = p_item_key;
  IF v_price IS NULL THEN
    RAISE EXCEPTION 'unknown item %', p_item_key;
  END IF;

  -- Khoá TRƯỚC khi kiểm (KOA-T18): lượt mua thứ hai chờ lượt đầu xong rồi mới thấy "đã có".
  PERFORM pg_advisory_xact_lock(hashtextextended(v_uid::text, 0));

  IF EXISTS (SELECT 1 FROM public.mascot_inventory WHERE user_id = v_uid AND item_key = p_item_key) THEN
    RAISE EXCEPTION 'already owned';
  END IF;

  SELECT COALESCE(SUM(amount), 0) INTO v_balance
    FROM public.mascot_transactions WHERE user_id = v_uid;

  IF v_balance < v_price THEN
    RAISE EXCEPTION 'insufficient coins';
  END IF;

  BEGIN
    INSERT INTO public.mascot_transactions (user_id, amount, reason, ref_key)
      VALUES (v_uid, -v_price, 'buy ' || p_item_key, 'buy:' || p_item_key);
    INSERT INTO public.mascot_inventory (user_id, item_key, equipped)
      VALUES (v_uid, p_item_key, true);
  EXCEPTION WHEN unique_violation THEN
    RAISE EXCEPTION 'already owned';
  END;

  RETURN v_balance - v_price;
END;
$$;

--
-- Name: buy_streak_freeze(); Type: FUNCTION; Schema: public; Owner: -
--

CREATE FUNCTION public.buy_streak_freeze() RETURNS integer
    LANGUAGE plpgsql SECURITY DEFINER
    SET search_path TO 'public'
    AS $$
BEGIN
  RETURN public.buy_streak_freeze(gen_random_uuid());
END;
$$;

--
-- Name: buy_streak_freeze(uuid); Type: FUNCTION; Schema: public; Owner: -
--

CREATE FUNCTION public.buy_streak_freeze(p_request_id uuid) RETURNS integer
    LANGUAGE plpgsql SECURITY DEFINER
    SET search_path TO 'public'
    AS $$
DECLARE
  v_uid UUID := auth.uid();
  v_price INTEGER;
  v_balance INTEGER;
  v_held INTEGER;
  v_ref TEXT;
BEGIN
  IF v_uid IS NULL THEN
    RAISE EXCEPTION 'not signed in';
  END IF;
  IF p_request_id IS NULL THEN
    RAISE EXCEPTION 'missing request id';
  END IF;

  SELECT price INTO v_price FROM public.shop_prices WHERE item_key = 'streak_freeze';
  IF v_price IS NULL THEN
    RAISE EXCEPTION 'unknown item streak_freeze';
  END IF;

  v_ref := 'freeze:' || p_request_id::text;

  -- Same lock as 20260815120000, taken before the holdings count as well as the
  -- balance: both are read-decide-write.
  PERFORM pg_advisory_xact_lock(hashtextextended(v_uid::text, 0));

  /* Asked and answered already? Converge, and say what the balance is.

     Checked INSIDE the lock and BEFORE the cap, on purpose: a retry of a
     purchase that has already gone through must not be refused for `freeze
     limit` just because the purchase it is retrying is the one that filled the
     drawer. */
  IF EXISTS (SELECT 1 FROM public.mascot_transactions
              WHERE user_id = v_uid AND ref_key = v_ref) THEN
    SELECT COALESCE(SUM(amount), 0) INTO v_balance
      FROM public.mascot_transactions WHERE user_id = v_uid;
    RETURN v_balance;
  END IF;

  SELECT count(*) INTO v_held
    FROM public.streak_freezes
    WHERE user_id = v_uid AND used_on IS NULL;
  IF v_held >= 2 THEN
    RAISE EXCEPTION 'freeze limit';
  END IF;

  SELECT COALESCE(SUM(amount), 0) INTO v_balance
    FROM public.mascot_transactions WHERE user_id = v_uid;

  IF v_balance < v_price THEN
    RAISE EXCEPTION 'insufficient coins';
  END IF;

  INSERT INTO public.mascot_transactions (user_id, amount, reason, ref_key)
    VALUES (v_uid, -v_price, 'buy streak_freeze', v_ref)
    ON CONFLICT (user_id, ref_key) DO NOTHING;

  /* The debit is the gate: if the row was already there, this call bought
     nothing and must not create a freeze either.

     ── and this branch is currently unreachable, which is said rather than
        assumed ──

     The advisory lock is taken *before* the EXISTS check above, so two callers
     carrying the same request id are serialised and the second one always
     returns there. Deleting these five lines therefore changes nothing that can
     be measured — a break-test that removed them left the whole suite green,
     which is the proof of unreachability rather than a rule without teeth.

     Kept anyway, and this is the reason: it is unreachable *because of the
     lock*, not because of anything in this block. Remove the lock — as
     break-test 5 does — and this becomes the only thing standing between a
     conflicting debit and a freeze nobody paid for. A guard whose premise is
     one line above it is worth the five lines. */
  IF NOT FOUND THEN
    SELECT COALESCE(SUM(amount), 0) INTO v_balance
      FROM public.mascot_transactions WHERE user_id = v_uid;
    RETURN v_balance;
  END IF;

  INSERT INTO public.streak_freezes (user_id) VALUES (v_uid);

  RETURN v_balance - v_price;
END;
$$;

--
-- Name: claim_ai_call(text); Type: FUNCTION; Schema: public; Owner: -
--

CREATE FUNCTION public.claim_ai_call(p_kind text) RETURNS boolean
    LANGUAGE sql SECURITY DEFINER
    SET search_path TO 'public'
    AS $$
  SELECT public.ai_gate(p_kind) IN ('ok', 'overage');
$$;

--
-- Name: claim_community_challenge(uuid, integer); Type: FUNCTION; Schema: public; Owner: -
--

CREATE FUNCTION public.claim_community_challenge(p_challenge uuid, p_offset_min integer DEFAULT 0) RETURNS integer
    LANGUAGE plpgsql SECURITY DEFINER
    SET search_path TO 'public'
    AS $$
DECLARE
  v_uid     uuid := auth.uid();
  c         public.community_challenges%ROWTYPE;
  v_claimed timestamptz;
  v_today   integer;
  MAX_PER_DAY CONSTANT integer := 800;  -- cùng trần với claim_quest_reward
BEGIN
  IF v_uid IS NULL THEN
    RAISE EXCEPTION 'not signed in' USING ERRCODE = '42501';
  END IF;
  SELECT * INTO c FROM public.community_challenges WHERE id = p_challenge;
  IF NOT FOUND THEN
    RAISE EXCEPTION 'challenge not found' USING ERRCODE = 'P0002';
  END IF;

  -- Khoá theo người dùng như claim_quest_reward: hai lần bấm đồng thời không
  -- cùng đọc "chưa nhận" rồi cùng trả.
  PERFORM pg_advisory_xact_lock(hashtextextended(v_uid::text, 0));

  SELECT claimed_at INTO v_claimed FROM public.community_challenge_members
  WHERE challenge_id = p_challenge AND user_id = v_uid;
  IF NOT FOUND THEN
    RAISE EXCEPTION 'not a member' USING ERRCODE = 'P0001';
  END IF;
  IF v_claimed IS NOT NULL THEN
    RAISE EXCEPTION 'already claimed' USING ERRCODE = '23505';
  END IF;
  IF public.community_challenge_progress(p_challenge, v_uid, p_offset_min) < c.target THEN
    RAISE EXCEPTION 'not completed' USING ERRCODE = '22023';
  END IF;

  IF c.reward_coins > 0 THEN
    -- KOA-T54 (5): như `claim_quest_reward` — xu khám phá (`x:`, một lần trọn đời) không tính vào trần ngày.
    SELECT coalesce(sum(amount), 0) INTO v_today FROM public.mascot_transactions
    WHERE user_id = v_uid AND amount > 0 AND COALESCE(ref_key, '') NOT LIKE 'x:%'
      AND created_at >= date_trunc('day', now());
    IF v_today + c.reward_coins > MAX_PER_DAY THEN
      RAISE EXCEPTION 'daily reward ceiling reached' USING ERRCODE = '22023';
    END IF;
    INSERT INTO public.mascot_transactions (user_id, amount, reason, ref_key)
    VALUES (v_uid, c.reward_coins, 'Thử thách: ' || c.title, 'cc:' || c.id)
    ON CONFLICT (user_id, ref_key) DO NOTHING;
  END IF;

  UPDATE public.community_challenge_members SET claimed_at = now()
  WHERE challenge_id = p_challenge AND user_id = v_uid;

  RETURN c.reward_coins;
END;
$$;

--
-- Name: claim_edge_rate_limit(text); Type: FUNCTION; Schema: public; Owner: -
--

CREATE FUNCTION public.claim_edge_rate_limit(p_bucket text) RETURNS boolean
    LANGUAGE plpgsql SECURITY DEFINER
    SET search_path TO 'public'
    AS $_$
DECLARE
  v_limit INTEGER;
  v_window TIMESTAMPTZ;
  v_attempts INTEGER;
BEGIN
  IF p_bucket = 'webhook:global' THEN
    v_limit := 120;
    v_window := date_trunc('minute', now());
  ELSIF p_bucket = 'usda:global' THEN
    v_limit := 600;
    v_window := date_trunc('hour', now());
  ELSIF p_bucket ~ '^verify:[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}$' THEN
    v_limit := 30;
    v_window := date_trunc('hour', now());
  ELSIF p_bucket ~ '^usda:[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}$' THEN
    v_limit := 60;
    v_window := date_trunc('hour', now());
  ELSE
    RETURN false;
  END IF;

  DELETE FROM public.edge_rate_limit_buckets
   WHERE bucket = p_bucket AND window_start < v_window - interval '2 hours';

  INSERT INTO public.edge_rate_limit_buckets (bucket, window_start, attempts)
  VALUES (p_bucket, v_window, 1)
  ON CONFLICT (bucket, window_start)
  DO UPDATE SET attempts = public.edge_rate_limit_buckets.attempts + 1,
                updated_at = now()
  RETURNING attempts INTO v_attempts;

  RETURN v_attempts <= v_limit;
END;
$_$;

--
-- Name: claim_quest_reward(text, text); Type: FUNCTION; Schema: public; Owner: -
--

CREATE FUNCTION public.claim_quest_reward(p_ref_key text, p_reason text DEFAULT ''::text) RETURNS integer
    LANGUAGE plpgsql SECURITY DEFINER
    SET search_path TO 'public'
    AS $$
DECLARE
  v_uid UUID := auth.uid();
  v_amount INTEGER;
  v_today INTEGER;
  v_rows INTEGER;
  MAX_PER_DAY CONSTANT INTEGER := 800;
BEGIN
  IF v_uid IS NULL THEN
    RAISE EXCEPTION 'not signed in';
  END IF;

  v_amount := public.reward_amount_for(p_ref_key);
  IF v_amount IS NULL THEN
    RAISE EXCEPTION 'unknown reward %', p_ref_key;
  END IF;

  PERFORM pg_advisory_xact_lock(hashtextextended(v_uid::text, 0));

  -- đã nhận rồi: 0, và không đụng trần ngày (KOA-T01)
  IF EXISTS (SELECT 1 FROM public.mascot_transactions WHERE user_id = v_uid AND ref_key = p_ref_key) THEN
    RETURN 0;
  END IF;

  -- khoá khám phá (`x:`) một lần trọn đời: ngoài trần ngày, và không tính vào trần
  IF p_ref_key NOT LIKE 'x:%' THEN
    SELECT COALESCE(SUM(amount), 0) INTO v_today
      FROM public.mascot_transactions
     WHERE user_id = v_uid
       AND amount > 0
       AND COALESCE(ref_key, '') NOT LIKE 'x:%'
       AND created_at >= date_trunc('day', now());

    IF v_today + v_amount > MAX_PER_DAY THEN
      RAISE EXCEPTION 'daily reward ceiling reached';
    END IF;
  END IF;

  INSERT INTO public.mascot_transactions (user_id, amount, reason, ref_key)
    VALUES (v_uid, v_amount, p_reason, p_ref_key)
    ON CONFLICT (user_id, ref_key) DO NOTHING;
  GET DIAGNOSTICS v_rows = ROW_COUNT;
  IF v_rows = 0 THEN
    RETURN 0;
  END IF;

  RETURN v_amount;
END;
$$;

--
-- Name: clean_koa_room(date); Type: FUNCTION; Schema: public; Owner: -
--

CREATE FUNCTION public.clean_koa_room(p_day date) RETURNS integer
    LANGUAGE plpgsql SECURITY DEFINER
    SET search_path TO 'public'
    AS $$
DECLARE
  v_uid UUID := auth.uid();
  PRICE CONSTANT INTEGER := 30;
  v_balance INTEGER;
  v_ref TEXT;
BEGIN
  IF v_uid IS NULL THEN
    RAISE EXCEPTION 'not signed in';
  END IF;
  -- ngày địa phương của máy: trong một ngày quanh ngày UTC của server
  IF p_day IS NULL
     OR p_day > (now() AT TIME ZONE 'UTC')::date + 1
     OR p_day < (now() AT TIME ZONE 'UTC')::date - 1 THEN
    RAISE EXCEPTION 'bad day';
  END IF;

  v_ref := 'clean:' || p_day::text;

  PERFORM pg_advisory_xact_lock(hashtextextended(v_uid::text, 0));

  SELECT COALESCE(SUM(amount), 0) INTO v_balance
    FROM public.mascot_transactions WHERE user_id = v_uid;

  -- đã dọn hôm ấy: không trừ lần hai
  IF EXISTS (SELECT 1 FROM public.mascot_transactions WHERE user_id = v_uid AND ref_key = v_ref) THEN
    RETURN v_balance;
  END IF;

  IF v_balance < PRICE THEN
    RAISE EXCEPTION 'insufficient coins';
  END IF;

  INSERT INTO public.mascot_transactions (user_id, amount, reason, ref_key)
    VALUES (v_uid, -PRICE, 'clean koa room', v_ref)
    ON CONFLICT (user_id, ref_key) DO NOTHING;

  RETURN v_balance - PRICE;
END;
$$;

--
-- Name: community_appeal(uuid, uuid, text); Type: FUNCTION; Schema: public; Owner: -
--

CREATE FUNCTION public.community_appeal(p_post_id uuid, p_comment_id uuid, p_message text) RETURNS void
    LANGUAGE plpgsql SECURITY DEFINER
    SET search_path TO 'public'
    AS $$
BEGIN
  IF char_length(coalesce(p_message, '')) > 500 THEN
    RAISE EXCEPTION 'message too long' USING ERRCODE = '22023';
  END IF;
  PERFORM public.community_request_review(p_post_id, p_comment_id);
  UPDATE community_review_requests SET message = coalesce(btrim(p_message), '')
  WHERE requester_id = auth.uid() AND status = 'open'
    AND post_id IS NOT DISTINCT FROM p_post_id AND comment_id IS NOT DISTINCT FROM p_comment_id;
END;
$$;

--
-- Name: community_art_usable(uuid, text); Type: FUNCTION; Schema: public; Owner: -
--

CREATE FUNCTION public.community_art_usable(p_art_id uuid, p_kind text) RETURNS void
    LANGUAGE plpgsql STABLE SECURITY DEFINER
    SET search_path TO 'public'
    AS $$
DECLARE
  a public.community_art%ROWTYPE;
BEGIN
  IF p_art_id IS NULL THEN
    RAISE EXCEPTION 'art required' USING ERRCODE = '22023';
  END IF;
  SELECT * INTO a FROM public.community_art WHERE id = p_art_id;
  IF NOT FOUND THEN
    RAISE EXCEPTION 'art not found' USING ERRCODE = 'P0002';
  END IF;
  IF a.kind <> p_kind THEN
    RAISE EXCEPTION 'art kind % does not match post kind %', a.kind, p_kind USING ERRCODE = '22023';
  END IF;
  IF NOT a.active THEN
    RAISE EXCEPTION 'art retired' USING ERRCODE = '22023';
  END IF;
END;
$$;

--
-- Name: community_blocked_between(uuid, uuid); Type: FUNCTION; Schema: public; Owner: -
--

CREATE FUNCTION public.community_blocked_between(a uuid, b uuid) RETURNS boolean
    LANGUAGE sql STABLE
    SET search_path TO 'public'
    AS $$
  SELECT CASE
    WHEN current_user IN ('authenticated', 'anon') THEN
      CASE WHEN auth.uid() = a THEN public.community_blocked_with(b)
           WHEN auth.uid() = b THEN public.community_blocked_with(a)
           ELSE false END
    ELSE EXISTS (
      SELECT 1 FROM public.community_blocks
      WHERE (blocker_id = a AND blocked_id = b) OR (blocker_id = b AND blocked_id = a))
  END;
$$;

--
-- Name: community_blocked_with(uuid); Type: FUNCTION; Schema: public; Owner: -
--

CREATE FUNCTION public.community_blocked_with(p_other uuid) RETURNS boolean
    LANGUAGE sql STABLE SECURITY DEFINER
    SET search_path TO 'public'
    AS $$
  SELECT EXISTS (
    SELECT 1 FROM public.community_blocks
    WHERE (blocker_id = auth.uid() AND blocked_id = p_other) OR (blocker_id = p_other AND blocked_id = auth.uid())
  );
$$;

--
-- Name: community_blocks_unfollow(); Type: FUNCTION; Schema: public; Owner: -
--

CREATE FUNCTION public.community_blocks_unfollow() RETURNS trigger
    LANGUAGE plpgsql SECURITY DEFINER
    SET search_path TO 'public'
    AS $$
BEGIN
  DELETE FROM public.community_follows
  WHERE (follower_id = NEW.blocker_id AND followee_id = NEW.blocked_id)
     OR (follower_id = NEW.blocked_id AND followee_id = NEW.blocker_id);
  RETURN NEW;
END;
$$;

--
-- Name: community_challenge_history(); Type: FUNCTION; Schema: public; Owner: -
--

CREATE FUNCTION public.community_challenge_history() RETURNS TABLE(id uuid, title text, description text, target integer, starts_on date, ends_on date, coins integer, claimed_at timestamp with time zone, title_en text, description_en text)
    LANGUAGE sql STABLE
    SET search_path TO 'public'
    AS $$
  SELECT c.id, c.title, c.description, c.target, c.starts_on, c.ends_on,
         coalesce(t.amount, 0)::integer, m.claimed_at,
         c.title_en, c.description_en
  FROM public.community_challenge_members m
  JOIN public.community_challenges c ON c.id = m.challenge_id
  LEFT JOIN public.mascot_transactions t ON t.user_id = m.user_id AND t.ref_key = 'cc:' || c.id::text
  WHERE m.user_id = auth.uid() AND m.claimed_at IS NOT NULL
  ORDER BY m.claimed_at DESC
  LIMIT 200;
$$;

--
-- Name: community_challenge_progress(uuid, uuid, integer); Type: FUNCTION; Schema: public; Owner: -
--

CREATE FUNCTION public.community_challenge_progress(p_challenge uuid, p_user uuid, p_offset_min integer) RETURNS integer
    LANGUAGE sql STABLE SECURITY DEFINER
    SET search_path TO 'public'
    AS $$
  SELECT count(DISTINCT ((s.date_time AT TIME ZONE 'UTC') + make_interval(mins => greatest(-720, least(840, coalesce(p_offset_min, 0)))))::date)::integer
  FROM public.workout_sessions s
  JOIN public.community_challenges c ON c.id = p_challenge
  WHERE s.user_id = p_user
    AND ((s.date_time AT TIME ZONE 'UTC') + make_interval(mins => greatest(-720, least(840, coalesce(p_offset_min, 0)))))::date
        BETWEEN c.starts_on AND c.ends_on;
$$;

--
-- Name: community_challenges_overview(integer); Type: FUNCTION; Schema: public; Owner: -
--

CREATE FUNCTION public.community_challenges_overview(p_offset_min integer DEFAULT 0) RETURNS TABLE(id uuid, title text, description text, target integer, starts_on date, ends_on date, reward_coins integer, participants integer, joined boolean, progress integer, claimed boolean, title_en text, description_en text)
    LANGUAGE plpgsql STABLE SECURITY DEFINER
    SET search_path TO 'public'
    AS $$
DECLARE
  v_uid uuid := auth.uid();
BEGIN
  IF v_uid IS NULL THEN
    RAISE EXCEPTION 'not signed in' USING ERRCODE = '42501';
  END IF;
  RETURN QUERY
  SELECT
    c.id, c.title, c.description, c.target, c.starts_on, c.ends_on, c.reward_coins,
    (SELECT count(*)::integer FROM public.community_challenge_members m WHERE m.challenge_id = c.id),
    me.user_id IS NOT NULL,
    CASE WHEN me.user_id IS NOT NULL THEN public.community_challenge_progress(c.id, v_uid, p_offset_min) ELSE 0 END,
    me.claimed_at IS NOT NULL,
    c.title_en, c.description_en
  FROM public.community_challenges c
  LEFT JOIN public.community_challenge_members me ON me.challenge_id = c.id AND me.user_id = v_uid
  -- Còn mở, hoặc hết hạn chưa quá 7 ngày (để người đã đạt vẫn kịp nhận).
  WHERE c.ends_on >= current_date - 7 AND c.starts_on <= current_date + 30
  ORDER BY (c.ends_on < current_date), c.ends_on ASC;
END;
$$;

--
-- Name: community_comment_count_bump(); Type: FUNCTION; Schema: public; Owner: -
--

CREATE FUNCTION public.community_comment_count_bump() RETURNS trigger
    LANGUAGE plpgsql SECURITY DEFINER
    SET search_path TO 'public'
    AS $$
DECLARE
  d integer := 0;
  pid uuid;
BEGIN
  IF TG_OP = 'INSERT' THEN
    pid := NEW.post_id;
    IF NOT NEW.hidden THEN d := 1; END IF;
  ELSIF TG_OP = 'DELETE' THEN
    pid := OLD.post_id;
    IF NOT OLD.hidden THEN d := -1; END IF;
  ELSE
    pid := NEW.post_id;
    IF OLD.hidden IS DISTINCT FROM NEW.hidden THEN
      d := CASE WHEN NEW.hidden THEN -1 ELSE 1 END;
    END IF;
  END IF;
  IF d <> 0 THEN
    UPDATE public.community_posts SET comment_count = greatest(comment_count + d, 0) WHERE id = pid;
  END IF;
  RETURN NULL;
END;
$$;

--
-- Name: community_comment_thread(); Type: FUNCTION; Schema: public; Owner: -
--

CREATE FUNCTION public.community_comment_thread() RETURNS trigger
    LANGUAGE plpgsql SECURITY DEFINER
    SET search_path TO 'public'
    AS $$
DECLARE
  v_parent public.community_comments%ROWTYPE;
BEGIN
  IF NEW.parent_id IS NULL THEN
    RETURN NEW;
  END IF;
  SELECT * INTO v_parent FROM public.community_comments WHERE id = NEW.parent_id;
  IF NOT FOUND THEN
    RAISE EXCEPTION 'reply target not found' USING ERRCODE = 'P0002';
  END IF;
  -- Trả lời một câu trả lời: gắn vào gốc của nó. Gốc thì không có cha, nên
  -- một bước là đủ — bất biến "cha luôn là gốc" được giữ từ lần ghi đầu.
  IF v_parent.parent_id IS NOT NULL THEN
    SELECT * INTO v_parent FROM public.community_comments WHERE id = v_parent.parent_id;
  END IF;
  IF v_parent.post_id <> NEW.post_id THEN
    RAISE EXCEPTION 'reply must be on the same post' USING ERRCODE = '22023';
  END IF;
  -- Không trả lời được một thứ mình không thấy: bình luận đã ẩn, hoặc của một
  -- người mình đã chặn / đã chặn mình.
  IF v_parent.hidden OR public.community_blocked_between(NEW.author_id, v_parent.author_id) THEN
    RAISE EXCEPTION 'reply target not available' USING ERRCODE = 'P0002';
  END IF;
  NEW.parent_id := v_parent.id;
  RETURN NEW;
END;
$$;

--
-- Name: community_count_bump(); Type: FUNCTION; Schema: public; Owner: -
--

CREATE FUNCTION public.community_count_bump() RETURNS trigger
    LANGUAGE plpgsql SECURITY DEFINER
    SET search_path TO 'public'
    AS $$
DECLARE
  d integer := CASE WHEN TG_OP = 'INSERT' THEN 1 ELSE -1 END;
  pid uuid := CASE WHEN TG_OP = 'INSERT' THEN NEW.post_id ELSE OLD.post_id END;
BEGIN
  IF TG_TABLE_NAME = 'community_likes' THEN
    UPDATE public.community_posts SET like_count = greatest(like_count + d, 0) WHERE id = pid;
  ELSIF TG_TABLE_NAME = 'community_saves' THEN
    UPDATE public.community_posts SET save_count = greatest(save_count + d, 0) WHERE id = pid;
  ELSIF TG_TABLE_NAME = 'community_comments' THEN
    UPDATE public.community_posts SET comment_count = greatest(comment_count + d, 0) WHERE id = pid;
  END IF;
  RETURN NULL;
END;
$$;

--
-- Name: community_find_posts(text); Type: FUNCTION; Schema: public; Owner: -
--

CREATE FUNCTION public.community_find_posts(p_q text) RETURNS TABLE(post_id uuid)
    LANGUAGE plpgsql STABLE SECURITY DEFINER
    SET search_path TO 'public'
    AS $$
DECLARE
  v_uid uuid := auth.uid();
  v_q   text := public.community_fold(btrim(coalesce(p_q, '')));
  v_pat text;
BEGIN
  IF v_uid IS NULL THEN
    RAISE EXCEPTION 'not signed in' USING ERRCODE = '42501';
  END IF;
  v_q := left(v_q, 40);
  IF char_length(v_q) < 2 THEN
    RETURN;
  END IF;
  -- Ký tự đại diện của LIKE thành chữ thường; `\` là ký tự thoát mặc định.
  v_pat := replace(replace(replace(v_q, '\', '\\'), '%', '\%'), '_', '\_');

  RETURN QUERY
  SELECT p.id
  FROM public.community_posts p
  WHERE p.kind IN ('workout', 'progress')
    AND (
      p.author_id = v_uid
      OR (
        NOT p.hidden
        AND NOT public.community_blocked_between(v_uid, p.author_id)
        AND (
          p.visibility = 'public'
          OR EXISTS (
            SELECT 1 FROM public.community_follows f
            WHERE f.follower_id = v_uid AND f.followee_id = p.author_id
          )
        )
      )
    )
    AND (
      public.community_fold(coalesce(p.caption, '')) LIKE v_pat || '%'
      OR public.community_fold(coalesce(p.caption, '')) LIKE '% ' || v_pat || '%'
      OR public.community_fold(coalesce(p.payload->>'title', '')) LIKE v_pat || '%'
      OR public.community_fold(coalesce(p.payload->>'title', '')) LIKE '% ' || v_pat || '%'
    )
  ORDER BY p.created_at DESC, p.id
  LIMIT 30;
END;
$$;

--
-- Name: community_find_recipes(text); Type: FUNCTION; Schema: public; Owner: -
--

CREATE FUNCTION public.community_find_recipes(p_q text) RETURNS TABLE(post_id uuid)
    LANGUAGE plpgsql STABLE SECURITY DEFINER
    SET search_path TO 'public'
    AS $$
DECLARE
  v_uid uuid := auth.uid();
  v_q   text := public.community_fold(btrim(coalesce(p_q, '')));
  v_pat text;
BEGIN
  IF v_uid IS NULL THEN
    RAISE EXCEPTION 'not signed in' USING ERRCODE = '42501';
  END IF;
  v_q := left(v_q, 40);
  IF char_length(v_q) < 2 THEN
    RETURN;
  END IF;
  -- Ký tự đại diện của LIKE thành chữ thường; `\` là ký tự thoát mặc định.
  v_pat := replace(replace(replace(v_q, '\', '\\'), '%', '\%'), '_', '\_');

  RETURN QUERY
  SELECT p.id
  FROM public.community_posts p
  WHERE p.kind = 'recipe'
    AND (
      p.author_id = v_uid
      OR (
        NOT p.hidden
        AND NOT public.community_blocked_between(v_uid, p.author_id)
        AND (
          p.visibility = 'public'
          OR EXISTS (
            SELECT 1 FROM public.community_follows f
            WHERE f.follower_id = v_uid AND f.followee_id = p.author_id
          )
        )
      )
    )
    -- Đầu tên, hoặc đầu một từ sau dấu cách. Một lần gập, hai mẫu (#116).
    AND public.community_fold(p.payload->>'title') LIKE ANY (ARRAY[v_pat || '%', '% ' || v_pat || '%'])
  ORDER BY p.created_at DESC, p.id
  LIMIT 30;
END;
$$;

--
-- Name: community_fold(text); Type: FUNCTION; Schema: public; Owner: -
--

CREATE FUNCTION public.community_fold(p text) RETURNS text
    LANGUAGE sql IMMUTABLE PARALLEL SAFE
    SET search_path TO 'public', 'pg_temp'
    AS $$
  SELECT lower(translate(coalesce(p, ''),
    'àÀáÁạẠảẢãÃâÂầẦấẤậẬẩẨẫẪăĂằẰắẮặẶẳẲẵẴAèÈéÉẹẸẻẺẽẼêÊềỀếẾệỆểỂễỄEìÌíÍịỊỉỈĩĨIòÒóÓọỌỏỎõÕôÔồỒốỐộỘổỔỗỖơƠờỜớỚợỢởỞỡỠOùÙúÚụỤủỦũŨưƯừỪứỨựỰửỬữỮUỳỲýÝỵỴỷỶỹỸYđĐD',
    'aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaeeeeeeeeeeeeeeeeeeeeeeeiiiiiiiiiiiooooooooooooooooooooooooooooooooooouuuuuuuuuuuuuuuuuuuuuuuyyyyyyyyyyyddd'));
$$;

--
-- Name: community_follow_suggestions(); Type: FUNCTION; Schema: public; Owner: -
--

CREATE FUNCTION public.community_follow_suggestions() RETURNS TABLE(user_id uuid, handle text, display_name text, mascot_id text, is_official boolean, bio text, recent_posts integer)
    LANGUAGE plpgsql STABLE SECURITY DEFINER
    SET search_path TO 'public'
    AS $$
DECLARE
  v_uid uuid := auth.uid();
BEGIN
  IF v_uid IS NULL THEN
    RAISE EXCEPTION 'not signed in' USING ERRCODE = '42501';
  END IF;

  RETURN QUERY
  SELECT s.user_id, s.handle, s.display_name, s.mascot_id, s.is_official, s.bio, s.n
  FROM (
    SELECT p.*,
           (SELECT count(*)::integer FROM public.community_posts x
            WHERE x.author_id = p.user_id AND x.visibility = 'public' AND NOT x.hidden
              AND x.created_at >= now() - interval '14 days') AS n
    FROM public.community_profiles p
    WHERE p.user_id <> v_uid
      AND NOT public.community_blocked_between(v_uid, p.user_id)
      AND NOT EXISTS (SELECT 1 FROM public.community_follows f WHERE f.follower_id = v_uid AND f.followee_id = p.user_id)
  ) s
  WHERE s.is_official OR s.n > 0
  ORDER BY s.is_official DESC, s.n DESC, s.handle
  LIMIT 10;
END;
$$;

--
-- Name: community_mark_notifications_read(); Type: FUNCTION; Schema: public; Owner: -
--

CREATE FUNCTION public.community_mark_notifications_read() RETURNS integer
    LANGUAGE plpgsql SECURITY DEFINER
    SET search_path TO 'public'
    AS $$
DECLARE
  v_uid uuid := auth.uid();
  v_n   integer;
BEGIN
  IF v_uid IS NULL THEN
    RAISE EXCEPTION 'not signed in' USING ERRCODE = '42501';
  END IF;
  UPDATE public.community_notifications SET read_at = now()
  WHERE user_id = v_uid AND read_at IS NULL;
  GET DIAGNOSTICS v_n = ROW_COUNT;
  RETURN v_n;
END;
$$;

--
-- Name: community_my_hidden_reasons(); Type: FUNCTION; Schema: public; Owner: -
--

CREATE FUNCTION public.community_my_hidden_reasons() RETURNS TABLE(post_id uuid, comment_id uuid, reporters integer, top_reason text, review_requested boolean, removed boolean, review_upheld boolean)
    LANGUAGE sql STABLE SECURITY DEFINER
    SET search_path TO 'public'
    AS $$
  WITH mine AS (
    SELECT p.id AS post_id, NULL::uuid AS comment_id, p.removed_at IS NOT NULL AS removed FROM community_posts p
     WHERE p.author_id = auth.uid() AND p.hidden
    UNION ALL
    SELECT NULL::uuid, c.id, c.removed_at IS NOT NULL FROM community_comments c
     WHERE c.author_id = auth.uid() AND c.hidden
  ),
  counted AS (
    SELECT m.post_id, m.comment_id, r.reason, count(DISTINCT r.reporter_id) AS n
      FROM mine m
      JOIN community_reports r
        ON (m.post_id IS NOT NULL AND r.post_id = m.post_id)
        OR (m.comment_id IS NOT NULL AND r.comment_id = m.comment_id)
     GROUP BY m.post_id, m.comment_id, r.reason
  )
  SELECT m.post_id, m.comment_id,
         coalesce((SELECT count(DISTINCT r.reporter_id)::int FROM community_reports r
                    WHERE (m.post_id IS NOT NULL AND r.post_id = m.post_id)
                       OR (m.comment_id IS NOT NULL AND r.comment_id = m.comment_id)), 0),
         (SELECT k.reason FROM counted k
           WHERE k.post_id IS NOT DISTINCT FROM m.post_id AND k.comment_id IS NOT DISTINCT FROM m.comment_id
           ORDER BY k.n DESC, array_position(ARRAY['harassment', 'inappropriate', 'misleading', 'spam', 'other'], k.reason)
           LIMIT 1),
         EXISTS (SELECT 1 FROM community_review_requests q
                  WHERE ((m.post_id IS NOT NULL AND q.post_id = m.post_id)
                     OR (m.comment_id IS NOT NULL AND q.comment_id = m.comment_id))
                    AND q.status = 'open'),
         m.removed,
         EXISTS (SELECT 1 FROM community_review_requests q
                  WHERE ((m.post_id IS NOT NULL AND q.post_id = m.post_id)
                     OR (m.comment_id IS NOT NULL AND q.comment_id = m.comment_id))
                    AND q.status = 'upheld')
    FROM mine m
$$;

--
-- Name: community_my_reports(); Type: FUNCTION; Schema: public; Owner: -
--

CREATE FUNCTION public.community_my_reports() RETURNS jsonb
    LANGUAGE plpgsql STABLE SECURITY DEFINER
    SET search_path TO 'public'
    AS $$
DECLARE
  v_uid uuid := auth.uid();
BEGIN
  IF v_uid IS NULL THEN
    RAISE EXCEPTION 'not signed in' USING ERRCODE = '42501';
  END IF;
  RETURN coalesce((
    SELECT jsonb_agg(jsonb_build_object(
      'id', r.id,
      'reason', r.reason, 'note', r.note, 'status', r.status, 'created_at', r.created_at,
      'target_type', CASE WHEN r.post_id IS NOT NULL THEN 'post'
                          WHEN r.comment_id IS NOT NULL THEN 'comment' ELSE 'user' END,
      'target_id', coalesce(r.post_id, r.comment_id, r.reported_user_id),
      'excerpt', CASE
        WHEN public.community_report_target_readable(v_uid, r.post_id, r.comment_id) THEN coalesce(
          (SELECT left(p.caption, 160) FROM community_posts p WHERE p.id = r.post_id),
          (SELECT left(c.body, 160) FROM community_comments c WHERE c.id = r.comment_id),
          (SELECT cp.display_name FROM community_profiles cp WHERE cp.user_id = r.reported_user_id))
        ELSE ''
      END,
      'removed', coalesce(
        (SELECT p.removed_at IS NOT NULL FROM community_posts p WHERE p.id = r.post_id),
        (SELECT c.removed_at IS NOT NULL FROM community_comments c WHERE c.id = r.comment_id),
        false))
      ORDER BY r.created_at DESC)
    FROM community_reports r WHERE r.reporter_id = v_uid), '[]'::jsonb);
END;
$$;

--
-- Name: community_notify(); Type: FUNCTION; Schema: public; Owner: -
--

CREATE FUNCTION public.community_notify() RETURNS trigger
    LANGUAGE plpgsql SECURITY DEFINER
    SET search_path TO 'public'
    AS $$
DECLARE
  v_to    uuid;
  v_actor uuid;
BEGIN
  IF TG_TABLE_NAME = 'community_likes' THEN
    SELECT author_id INTO v_to FROM public.community_posts WHERE id = NEW.post_id;
    v_actor := NEW.user_id;
  ELSIF TG_TABLE_NAME = 'community_comments' THEN
    SELECT author_id INTO v_to FROM public.community_posts WHERE id = NEW.post_id;
    v_actor := NEW.author_id;
  ELSE
    v_to := NEW.followee_id;
    v_actor := NEW.follower_id;
  END IF;

  -- Người thích có thể chưa có hồ sơ cộng đồng (thích không đòi hồ sơ); khi
  -- ấy không có tên nào để hiện, và không báo.
  IF v_to IS NULL OR v_to = v_actor
     OR NOT EXISTS (SELECT 1 FROM public.community_profiles WHERE user_id = v_actor)
     OR public.community_blocked_between(v_to, v_actor) THEN
    RETURN NEW;
  END IF;

  IF TG_TABLE_NAME = 'community_likes' THEN
    INSERT INTO public.community_notifications (user_id, actor_id, kind, post_id)
    VALUES (v_to, v_actor, 'like', NEW.post_id) ON CONFLICT DO NOTHING;
  ELSIF TG_TABLE_NAME = 'community_comments' THEN
    INSERT INTO public.community_notifications (user_id, actor_id, kind, post_id, comment_id)
    VALUES (v_to, v_actor, 'comment', NEW.post_id, NEW.id);
  ELSE
    INSERT INTO public.community_notifications (user_id, actor_id, kind)
    VALUES (v_to, v_actor, 'follow') ON CONFLICT DO NOTHING;
  END IF;
  RETURN NEW;
END;
$$;

--
-- Name: community_notify_filter(); Type: FUNCTION; Schema: public; Owner: -
--

CREATE FUNCTION public.community_notify_filter() RETURNS trigger
    LANGUAGE plpgsql SECURITY DEFINER
    SET search_path TO 'public'
    AS $$
DECLARE
  s public.community_settings%ROWTYPE;
BEGIN
  SELECT * INTO s FROM public.community_settings WHERE user_id = NEW.user_id;
  IF NOT FOUND THEN
    RETURN NEW;
  END IF;
  IF (NEW.kind = 'like' AND NOT s.notify_likes)
     OR (NEW.kind IN ('comment', 'reply') AND NOT s.notify_comments)
     OR (NEW.kind = 'mention' AND NOT s.notify_mentions)
     OR (NEW.kind = 'follow' AND NOT s.notify_follows)
     OR (NEW.kind = 'save' AND NOT s.notify_saves)
     OR (NEW.kind = 'try' AND NOT s.notify_tries)
     OR (NEW.kind = 'challenge_milestone' AND NOT s.notify_challenges) THEN
    RETURN NULL;
  END IF;
  RETURN NEW;
END;
$$;

--
-- Name: community_notify_milestone(); Type: FUNCTION; Schema: public; Owner: -
--

CREATE FUNCTION public.community_notify_milestone() RETURNS trigger
    LANGUAGE plpgsql SECURITY DEFINER
    SET search_path TO 'public'
    AS $$
DECLARE
  m record;
  v_done integer;
BEGIN
  FOR m IN
    SELECT cm.challenge_id, cm.offset_min, c.target
    FROM public.community_challenge_members cm
    JOIN public.community_challenges c ON c.id = cm.challenge_id
    WHERE cm.user_id = NEW.user_id
      AND cm.claimed_at IS NULL
      AND c.ends_on >= (NEW.date_time AT TIME ZONE 'UTC')::date - 1
      AND c.starts_on <= (NEW.date_time AT TIME ZONE 'UTC')::date + 1
  LOOP
    v_done := public.community_challenge_progress(m.challenge_id, NEW.user_id, m.offset_min);
    IF v_done >= m.target THEN
      INSERT INTO public.community_notifications (user_id, kind, challenge_id, milestone)
      VALUES (NEW.user_id, 'challenge_milestone', m.challenge_id, 100) ON CONFLICT DO NOTHING;
    ELSIF v_done * 2 >= m.target THEN
      INSERT INTO public.community_notifications (user_id, kind, challenge_id, milestone)
      VALUES (NEW.user_id, 'challenge_milestone', m.challenge_id, 50) ON CONFLICT DO NOTHING;
    END IF;
  END LOOP;
  RETURN NEW;
EXCEPTION WHEN OTHERS THEN
  -- Một thông báo hỏng KHÔNG được làm hỏng việc lưu buổi tập — thứ người dùng
  -- vừa bấm Lưu. Ghi cảnh báo vào log của Postgres thay vì nuốt im lặng.
  RAISE WARNING 'community_notify_milestone: % (%)', SQLERRM, SQLSTATE;
  RETURN NEW;
END;
$$;

--
-- Name: community_notify_more(); Type: FUNCTION; Schema: public; Owner: -
--

CREATE FUNCTION public.community_notify_more() RETURNS trigger
    LANGUAGE plpgsql SECURITY DEFINER
    SET search_path TO 'public'
    AS $$
DECLARE
  v_to   uuid;
  v_kind text := CASE TG_TABLE_NAME WHEN 'community_saves' THEN 'save' ELSE 'try' END;
BEGIN
  IF TG_OP = 'DELETE' THEN
    DELETE FROM public.community_notifications
    WHERE kind = v_kind AND post_id = OLD.post_id AND actor_id = OLD.user_id;
    RETURN OLD;
  END IF;
  SELECT author_id INTO v_to FROM public.community_posts WHERE id = NEW.post_id;
  -- Cùng luật với #13: không tự báo cho mình, người gây ra phải có hồ sơ (thông
  -- báo nói TÊN họ), và không báo qua một cặp đã chặn nhau.
  IF v_to IS NULL OR v_to = NEW.user_id
     OR NOT EXISTS (SELECT 1 FROM public.community_profiles WHERE user_id = NEW.user_id)
     OR public.community_blocked_between(v_to, NEW.user_id) THEN
    RETURN NEW;
  END IF;
  INSERT INTO public.community_notifications (user_id, actor_id, kind, post_id)
  VALUES (v_to, NEW.user_id, v_kind, NEW.post_id) ON CONFLICT DO NOTHING;
  RETURN NEW;
END;
$$;

--
-- Name: community_notify_thread(); Type: FUNCTION; Schema: public; Owner: -
--

CREATE FUNCTION public.community_notify_thread() RETURNS trigger
    LANGUAGE plpgsql SECURITY DEFINER
    SET search_path TO 'public'
    AS $$
DECLARE
  v_actor  uuid := NEW.author_id;
  v_to     uuid;
  v_handle text;
  v_target uuid;
BEGIN
  -- Như #13: người làm phải có hồ sơ (bình luận vốn đã đòi hồ sơ, giữ cho rõ).
  IF NOT EXISTS (SELECT 1 FROM public.community_profiles WHERE user_id = v_actor) THEN
    RETURN NEW;
  END IF;

  -- Trả lời: báo tác giả bình luận cha.
  IF NEW.parent_id IS NOT NULL THEN
    SELECT author_id INTO v_to FROM public.community_comments WHERE id = NEW.parent_id;
    IF v_to IS NOT NULL AND v_to <> v_actor AND NOT public.community_blocked_between(v_to, v_actor) THEN
      -- Chủ bài vừa nhận `comment` cho đúng bình luận này (trigger của #13 chạy
      -- trước) → đổi thành `reply`, không thêm dòng thứ hai.
      UPDATE public.community_notifications SET kind = 'reply'
      WHERE user_id = v_to AND comment_id = NEW.id AND kind = 'comment';
      IF NOT FOUND THEN
        INSERT INTO public.community_notifications (user_id, actor_id, kind, post_id, comment_id)
        VALUES (v_to, v_actor, 'reply', NEW.post_id, NEW.id) ON CONFLICT DO NOTHING;
      END IF;
    END IF;
  END IF;

  -- Nhắc: mỗi handle một lần; handle không kết thúc bằng dấu chấm (câu văn
  -- "…cảm ơn @minh." không nhắc một người tên "minh.").
  FOR v_handle IN
    SELECT DISTINCT m[1] FROM regexp_matches(lower(NEW.body), '@([a-z0-9_.]*[a-z0-9_])', 'g') AS m
  LOOP
    SELECT user_id INTO v_target FROM public.community_profiles WHERE handle = v_handle;
    CONTINUE WHEN v_target IS NULL OR v_target = v_actor OR public.community_blocked_between(v_target, v_actor);
    -- Chỉ nhắc người XEM ĐƯỢC bài (vị từ của policy "Readers see visible posts",
    -- với người được nhắc thay cho auth.uid()). Xem đầu tệp.
    CONTINUE WHEN NOT EXISTS (
      SELECT 1 FROM public.community_posts p
      WHERE p.id = NEW.post_id
        AND (
          p.author_id = v_target
          OR (
            NOT p.hidden
            AND NOT public.community_blocked_between(v_target, p.author_id)
            AND (
              p.visibility = 'public'
              OR EXISTS (
                SELECT 1 FROM public.community_follows f
                WHERE f.follower_id = v_target AND f.followee_id = p.author_id
              )
            )
          )
        )
    );
    INSERT INTO public.community_comment_mentions (comment_id, user_id) VALUES (NEW.id, v_target) ON CONFLICT DO NOTHING;
    INSERT INTO public.community_notifications (user_id, actor_id, kind, post_id, comment_id)
    VALUES (v_target, v_actor, 'mention', NEW.post_id, NEW.id) ON CONFLICT DO NOTHING;
  END LOOP;
  RETURN NEW;
END;
$$;

--
-- Name: community_post_readable_by(uuid, uuid); Type: FUNCTION; Schema: public; Owner: -
--

CREATE FUNCTION public.community_post_readable_by(p_viewer uuid, p_post uuid) RETURNS boolean
    LANGUAGE sql STABLE SECURITY DEFINER
    SET search_path TO 'public'
    AS $$
  SELECT EXISTS (
    SELECT 1 FROM public.community_posts p
    WHERE p.id = p_post
      AND (
        p.author_id = p_viewer
        OR (
          NOT p.hidden
          AND NOT public.community_blocked_between(p_viewer, p.author_id)
          AND (
            p.visibility = 'public'
            OR EXISTS (
              SELECT 1 FROM public.community_follows f
              WHERE f.follower_id = p_viewer AND f.followee_id = p.author_id
            )
          )
        )
      )
  )
$$;

--
-- Name: community_posting_guard(); Type: FUNCTION; Schema: public; Owner: -
--

CREATE FUNCTION public.community_posting_guard() RETURNS trigger
    LANGUAGE plpgsql SECURITY DEFINER
    SET search_path TO 'public'
    AS $$
DECLARE
  v_author uuid := NEW.author_id;
  v_until  timestamptz;
  n        integer;
BEGIN
  IF public.app_role_of(v_author) IN ('moderator', 'admin') THEN
    RETURN NEW;
  END IF;

  SELECT r.until INTO v_until FROM public.community_restrictions r WHERE r.user_id = v_author AND r.until > now();
  IF v_until IS NOT NULL THEN
    RAISE EXCEPTION 'posting restricted until %', v_until USING ERRCODE = 'CR001';
  END IF;

  IF TG_TABLE_NAME = 'community_posts' THEN
    SELECT count(*) INTO n FROM public.community_posts
    WHERE author_id = v_author AND created_at > now() - interval '60 minutes';
    IF n >= 10 THEN
      RAISE EXCEPTION 'post limit reached: at most 10 posts per hour' USING ERRCODE = '54000';
    END IF;
  ELSE
    SELECT count(*) INTO n FROM public.community_comments
    WHERE author_id = v_author AND created_at > now() - interval '60 minutes';
    IF n >= 30 THEN
      RAISE EXCEPTION 'comment limit reached: at most 30 comments per hour' USING ERRCODE = '54000';
    END IF;
  END IF;
  RETURN NEW;
END;
$$;

--
-- Name: community_posts_art_check(); Type: FUNCTION; Schema: public; Owner: -
--

CREATE FUNCTION public.community_posts_art_check() RETURNS trigger
    LANGUAGE plpgsql SECURITY DEFINER
    SET search_path TO 'public'
    AS $$
DECLARE
  a public.community_art%ROWTYPE;
BEGIN
  IF NEW.art_id IS NULL THEN
    RETURN NEW;
  END IF;
  -- Gắn lại đúng ảnh cũ (ví dụ sửa chú thích) không bị hỏi lại "còn dùng":
  -- một ảnh bị tắt SAU khi bài đã đăng không được làm bài ấy không sửa nổi.
  IF TG_OP = 'UPDATE' AND NEW.art_id IS NOT DISTINCT FROM OLD.art_id AND NEW.kind = OLD.kind THEN
    RETURN NEW;
  END IF;
  SELECT * INTO a FROM public.community_art WHERE id = NEW.art_id;
  IF NOT FOUND THEN
    RAISE EXCEPTION 'art not found' USING ERRCODE = 'P0002';
  END IF;
  IF a.kind <> NEW.kind THEN
    RAISE EXCEPTION 'art kind % does not match post kind %', a.kind, NEW.kind USING ERRCODE = '22023';
  END IF;
  IF NOT a.active THEN
    RAISE EXCEPTION 'art retired' USING ERRCODE = '22023';
  END IF;
  RETURN NEW;
END;
$$;

--
-- Name: community_profiles_guard(); Type: FUNCTION; Schema: public; Owner: -
--

CREATE FUNCTION public.community_profiles_guard() RETURNS trigger
    LANGUAGE plpgsql
    SET search_path TO 'public'
    AS $$
BEGIN
  IF current_user IN ('authenticated', 'anon') THEN
    IF TG_OP = 'INSERT' THEN
      NEW.is_official := false;
    ELSE
      NEW.is_official := OLD.is_official;
    END IF;
  END IF;
  NEW.updated_at := now();
  RETURN NEW;
END;
$$;

--
-- Name: community_report_target_readable(uuid, uuid, uuid); Type: FUNCTION; Schema: public; Owner: -
--

CREATE FUNCTION public.community_report_target_readable(p_viewer uuid, p_post uuid, p_comment uuid) RETURNS boolean
    LANGUAGE sql STABLE SECURITY DEFINER
    SET search_path TO 'public'
    AS $$
  SELECT
    -- Mọi đích không rỗng đều phải đọc được (báo cáo thường chỉ có một đích;
    -- báo cáo hai đích thì cả hai đều phải đọc được, vì trích đoạn lấy bài trước).
    (p_post IS NULL OR public.community_post_readable_by(p_viewer, p_post))
    AND (p_comment IS NULL OR EXISTS (
      SELECT 1 FROM public.community_comments c
      WHERE c.id = p_comment
        AND public.community_post_readable_by(p_viewer, c.post_id)
        AND (
          c.author_id = p_viewer
          OR (NOT c.hidden AND NOT public.community_blocked_between(p_viewer, c.author_id))
        )
    ))
    -- Báo cáo một NGƯỜI (cả hai đều NULL): không lộ nội dung — trích đoạn là
    -- display_name, hồ sơ đọc được bởi mọi người đã đăng nhập.
$$;

--
-- Name: community_reporter_eligible(uuid); Type: FUNCTION; Schema: public; Owner: -
--

CREATE FUNCTION public.community_reporter_eligible(p_user uuid) RETURNS boolean
    LANGUAGE sql STABLE SECURITY DEFINER
    SET search_path TO 'public'
    AS $$
  SELECT
    coalesce((SELECT u.created_at <= now() - interval '30 days' FROM auth.users u WHERE u.id = p_user), false)
    AND (
         EXISTS (SELECT 1 FROM community_posts x WHERE x.author_id = p_user AND x.created_at >= now() - interval '30 days')
      OR EXISTS (SELECT 1 FROM community_comments x WHERE x.author_id = p_user AND x.created_at >= now() - interval '30 days')
      OR EXISTS (SELECT 1 FROM community_likes x WHERE x.user_id = p_user AND x.created_at >= now() - interval '30 days')
      OR EXISTS (SELECT 1 FROM community_saves x WHERE x.user_id = p_user AND x.created_at >= now() - interval '30 days')
      OR EXISTS (SELECT 1 FROM community_post_tries x WHERE x.user_id = p_user AND x.tried_at >= now() - interval '30 days')
      OR EXISTS (SELECT 1 FROM community_follows x WHERE x.follower_id = p_user AND x.created_at >= now() - interval '30 days')
      OR EXISTS (SELECT 1 FROM community_challenge_members x WHERE x.user_id = p_user AND x.joined_at >= now() - interval '30 days')
      OR EXISTS (SELECT 1 FROM workout_sessions x WHERE x.user_id = p_user AND x.date_time >= now() - interval '30 days')
    )
$$;

--
-- Name: community_reports_autohide(); Type: FUNCTION; Schema: public; Owner: -
--

CREATE FUNCTION public.community_reports_autohide() RETURNS trigger
    LANGUAGE plpgsql SECURITY DEFINER
    SET search_path TO 'public'
    AS $$
BEGIN
  IF NEW.post_id IS NOT NULL AND (
    SELECT count(DISTINCT reporter_id) FROM public.community_reports WHERE post_id = NEW.post_id AND status = 'open' AND counted
  ) >= 3 THEN
    UPDATE public.community_posts SET hidden = true WHERE id = NEW.post_id;
  END IF;
  IF NEW.comment_id IS NOT NULL AND (
    SELECT count(DISTINCT reporter_id) FROM public.community_reports WHERE comment_id = NEW.comment_id AND status = 'open' AND counted
  ) >= 3 THEN
    UPDATE public.community_comments SET hidden = true WHERE id = NEW.comment_id;
  END IF;
  RETURN NEW;
END;
$$;

--
-- Name: community_reports_guard(); Type: FUNCTION; Schema: public; Owner: -
--

CREATE FUNCTION public.community_reports_guard() RETURNS trigger
    LANGUAGE plpgsql SECURITY DEFINER
    SET search_path TO 'public'
    AS $$
BEGIN
  IF (SELECT count(*) FROM community_reports
       WHERE reporter_id = NEW.reporter_id AND created_at > now() - interval '24 hours') >= 10 THEN
    RAISE EXCEPTION 'report limit reached: at most 10 reports in 24 hours' USING ERRCODE = '54000';
  END IF;
  IF NOT public.community_report_target_readable(NEW.reporter_id, NEW.post_id, NEW.comment_id) THEN
    RAISE EXCEPTION 'cannot report content you cannot read' USING ERRCODE = '42501';
  END IF;
  NEW.counted := public.community_reporter_eligible(NEW.reporter_id);
  RETURN NEW;
END;
$$;

--
-- Name: community_reports_hide_for_reporter(); Type: FUNCTION; Schema: public; Owner: -
--

CREATE FUNCTION public.community_reports_hide_for_reporter() RETURNS trigger
    LANGUAGE plpgsql SECURITY DEFINER
    SET search_path TO 'public'
    AS $$
BEGIN
  IF NEW.post_id IS NOT NULL THEN
    INSERT INTO community_post_hides (user_id, post_id) VALUES (NEW.reporter_id, NEW.post_id)
    ON CONFLICT DO NOTHING;
  END IF;
  RETURN NEW;
END;
$$;

--
-- Name: community_request_review(uuid, uuid); Type: FUNCTION; Schema: public; Owner: -
--

CREATE FUNCTION public.community_request_review(p_post_id uuid DEFAULT NULL::uuid, p_comment_id uuid DEFAULT NULL::uuid) RETURNS void
    LANGUAGE plpgsql SECURITY DEFINER
    SET search_path TO 'public'
    AS $$
BEGIN
  IF auth.uid() IS NULL THEN
    RAISE EXCEPTION 'not signed in' USING ERRCODE = '42501';
  END IF;
  IF num_nonnulls(p_post_id, p_comment_id) <> 1 THEN
    RAISE EXCEPTION 'exactly one of post or comment' USING ERRCODE = '22023';
  END IF;
  IF p_post_id IS NOT NULL AND NOT EXISTS (
    SELECT 1 FROM community_posts WHERE id = p_post_id AND author_id = auth.uid() AND hidden
      AND removed_at IS NULL
  ) THEN
    RAISE EXCEPTION 'no hidden post of yours' USING ERRCODE = 'P0002';
  END IF;
  IF p_comment_id IS NOT NULL AND NOT EXISTS (
    SELECT 1 FROM community_comments WHERE id = p_comment_id AND author_id = auth.uid() AND hidden
      AND removed_at IS NULL
  ) THEN
    RAISE EXCEPTION 'no hidden comment of yours' USING ERRCODE = 'P0002';
  END IF;
  INSERT INTO community_review_requests (requester_id, post_id, comment_id)
  VALUES (auth.uid(), p_post_id, p_comment_id);
END;
$$;

--
-- Name: community_search_profiles(text); Type: FUNCTION; Schema: public; Owner: -
--

CREATE FUNCTION public.community_search_profiles(p_q text) RETURNS TABLE(user_id uuid, handle text, display_name text, mascot_id text, is_official boolean, bio text, i_follow boolean)
    LANGUAGE plpgsql STABLE SECURITY DEFINER
    SET search_path TO 'public'
    AS $$
DECLARE
  v_uid uuid := auth.uid();
  v_q   text := public.community_fold(btrim(coalesce(p_q, '')));
  v_pat text;
BEGIN
  IF v_uid IS NULL THEN
    RAISE EXCEPTION 'not signed in' USING ERRCODE = '42501';
  END IF;
  v_q := left(ltrim(v_q, '@'), 40);
  IF char_length(v_q) < 2 THEN
    RETURN;
  END IF;
  -- Ký tự đại diện của LIKE thành chữ thường; `\` là ký tự thoát mặc định.
  v_pat := replace(replace(replace(v_q, '\', '\\'), '%', '\%'), '_', '\_');

  RETURN QUERY
  SELECT p.user_id, p.handle, p.display_name, p.mascot_id, p.is_official, p.bio,
         EXISTS (SELECT 1 FROM public.community_follows f WHERE f.follower_id = v_uid AND f.followee_id = p.user_id)
  FROM public.community_profiles p
  WHERE p.user_id <> v_uid
    AND NOT public.community_blocked_between(v_uid, p.user_id)
    AND (
      p.handle LIKE v_pat || '%'
      -- Đầu tên, hoặc đầu một từ sau dấu cách, trên tên ĐÃ GẬP SẴN (#150).
      OR p.display_name_folded LIKE ANY (ARRAY[v_pat || '%', '% ' || v_pat || '%'])
    )
  -- Gõ đúng handle thì người ấy đứng đầu, rồi tài khoản chính thức.
  ORDER BY (p.handle = v_q) DESC, p.is_official DESC, p.handle
  LIMIT 20;
END;
$$;

--
-- Name: community_set_comments_off(uuid, boolean); Type: FUNCTION; Schema: public; Owner: -
--

CREATE FUNCTION public.community_set_comments_off(p_post_id uuid, p_off boolean) RETURNS void
    LANGUAGE plpgsql SECURITY DEFINER
    SET search_path TO 'public'
    AS $$
DECLARE
  v_uid uuid := auth.uid();
BEGIN
  IF v_uid IS NULL THEN
    RAISE EXCEPTION 'not signed in' USING ERRCODE = '42501';
  END IF;
  IF p_off IS NULL THEN
    RAISE EXCEPTION 'p_off is required' USING ERRCODE = '22023';
  END IF;
  -- "Không phải bài của mình" và "không có bài" là một lỗi: không dò được bài
  -- của người khác có tồn tại hay không.
  UPDATE public.community_posts SET comments_off = p_off
  WHERE id = p_post_id AND author_id = v_uid;
  IF NOT FOUND THEN
    RAISE EXCEPTION 'post not found' USING ERRCODE = 'P0002';
  END IF;
END;
$$;

--
-- Name: community_try_count_bump(); Type: FUNCTION; Schema: public; Owner: -
--

CREATE FUNCTION public.community_try_count_bump() RETURNS trigger
    LANGUAGE plpgsql SECURITY DEFINER
    SET search_path TO 'public'
    AS $$
DECLARE
  d integer := CASE WHEN TG_OP = 'INSERT' THEN 1 ELSE -1 END;
  pid uuid := CASE WHEN TG_OP = 'INSERT' THEN NEW.post_id ELSE OLD.post_id END;
BEGIN
  UPDATE public.community_posts SET try_count = greatest(try_count + d, 0) WHERE id = pid;
  RETURN NULL;
END;
$$;

--
-- Name: community_unnotify(); Type: FUNCTION; Schema: public; Owner: -
--

CREATE FUNCTION public.community_unnotify() RETURNS trigger
    LANGUAGE plpgsql SECURITY DEFINER
    SET search_path TO 'public'
    AS $$
BEGIN
  IF TG_TABLE_NAME = 'community_likes' THEN
    DELETE FROM public.community_notifications
    WHERE kind = 'like' AND post_id = OLD.post_id AND actor_id = OLD.user_id;
    RETURN OLD;
  ELSIF TG_TABLE_NAME = 'community_follows' THEN
    DELETE FROM public.community_notifications
    WHERE kind = 'follow' AND user_id = OLD.followee_id AND actor_id = OLD.follower_id;
    RETURN OLD;
  END IF;
  -- community_comments, UPDATE: vừa bị ẩn.
  DELETE FROM public.community_notifications WHERE comment_id = NEW.id;
  RETURN NEW;
END;
$$;

--
-- Name: community_useful_bump(); Type: FUNCTION; Schema: public; Owner: -
--

CREATE FUNCTION public.community_useful_bump() RETURNS trigger
    LANGUAGE plpgsql SECURITY DEFINER
    SET search_path TO 'public'
    AS $$
DECLARE
  d      integer := CASE WHEN TG_OP = 'INSERT' THEN 1 ELSE -1 END;
  r      record;
  actor  uuid;
  w      integer;
  author uuid;
BEGIN
  IF TG_OP = 'INSERT' THEN r := NEW; ELSE r := OLD; END IF;
  IF TG_TABLE_NAME = 'community_comments' THEN
    actor := r.author_id;
    w := 2;
  ELSE
    actor := r.user_id;
    w := CASE TG_TABLE_NAME WHEN 'community_post_tries' THEN 4 WHEN 'community_saves' THEN 3 ELSE 1 END;
  END IF;

  SELECT p.author_id INTO author FROM public.community_posts p WHERE p.id = r.post_id;
  -- Bài đã xoá (cascade) hay chính tác giả: không có gì để cộng.
  IF author IS NULL OR actor = author THEN
    RETURN NULL;
  END IF;

  -- Bình luận: chỉ câu ĐẦU TIÊN của một người cộng, chỉ câu CUỐI CÙNG bị xoá
  -- mới trừ. AFTER trigger: dòng mới đã có trong bảng, dòng xoá đã ra khỏi.
  -- (IF lồng chứ không `AND`: PL/pgSQL dựng cả biểu thức, và dòng của bảng
  -- thích/lưu/thử không có cột `id`.)
  IF TG_TABLE_NAME = 'community_comments' THEN
    IF EXISTS (
      SELECT 1 FROM public.community_comments c
      WHERE c.post_id = r.post_id AND c.author_id = actor AND c.id <> r.id
    ) THEN
      RETURN NULL;
    END IF;
  END IF;

  UPDATE public.community_posts SET useful_score = greatest(useful_score + d * w, 0) WHERE id = r.post_id;
  RETURN NULL;
END;
$$;

--
-- Name: community_user_badges(uuid); Type: FUNCTION; Schema: public; Owner: -
--

CREATE FUNCTION public.community_user_badges(p_user uuid) RETURNS TABLE(challenge_id uuid, title text)
    LANGUAGE plpgsql STABLE SECURITY DEFINER
    SET search_path TO 'public'
    AS $$
DECLARE
  v_uid uuid := auth.uid();
BEGIN
  IF v_uid IS NULL THEN
    RAISE EXCEPTION 'not signed in' USING ERRCODE = '42501';
  END IF;
  IF p_user IS NULL THEN
    RETURN;
  END IF;
  IF NOT coalesce((SELECT s.show_badges FROM public.community_settings s WHERE s.user_id = p_user), false) THEN
    RETURN;
  END IF;
  IF public.community_blocked_between(v_uid, p_user) THEN
    RETURN;
  END IF;

  RETURN QUERY
  SELECT c.id, c.title
  FROM public.community_challenge_members m
  JOIN public.community_challenges c ON c.id = m.challenge_id
  WHERE m.user_id = p_user AND m.claimed_at IS NOT NULL
  ORDER BY m.claimed_at DESC
  LIMIT 50;
END;
$$;

--
-- Name: community_user_stats(uuid); Type: FUNCTION; Schema: public; Owner: -
--

CREATE FUNCTION public.community_user_stats(p_user uuid) RETURNS TABLE(posts integer, likes integer, tries integer)
    LANGUAGE plpgsql STABLE SECURITY DEFINER
    SET search_path TO 'public'
    AS $$
DECLARE
  v_uid uuid := auth.uid();
BEGIN
  IF v_uid IS NULL THEN
    RAISE EXCEPTION 'not signed in' USING ERRCODE = '42501';
  END IF;
  IF public.community_blocked_between(v_uid, p_user) THEN
    RETURN;
  END IF;
  RETURN QUERY
  WITH seen AS (
    SELECT p.id, p.like_count
    FROM public.community_posts p
    WHERE p.author_id = p_user
      AND (
        p_user = v_uid
        OR (
          NOT p.hidden
          AND (
            p.visibility = 'public'
            OR EXISTS (SELECT 1 FROM public.community_follows f WHERE f.follower_id = v_uid AND f.followee_id = p_user)
          )
        )
      )
  )
  SELECT
    (SELECT count(*) FROM seen)::integer,
    (SELECT coalesce(sum(like_count), 0) FROM seen)::integer,
    (SELECT count(*) FROM public.community_post_tries t WHERE t.post_id IN (SELECT id FROM seen))::integer;
END;
$$;

--
-- Name: current_tier(); Type: FUNCTION; Schema: public; Owner: -
--

CREATE FUNCTION public.current_tier() RETURNS text
    LANGUAGE sql STABLE SECURITY DEFINER
    SET search_path TO 'public'
    AS $$
  SELECT COALESCE(
    (SELECT tier FROM public.entitlements
      WHERE user_id = auth.uid()
        AND (expires_at IS NULL OR expires_at > now())),
    'free');
$$;

--
-- Name: dm_can_message(uuid, uuid); Type: FUNCTION; Schema: public; Owner: -
--

CREATE FUNCTION public.dm_can_message(p_me uuid, p_other uuid) RETURNS boolean
    LANGUAGE sql STABLE SECURITY DEFINER
    SET search_path TO 'public'
    AS $$
  SELECT p_me <> p_other
    AND EXISTS (SELECT 1 FROM community_profiles WHERE user_id = p_me)
    AND EXISTS (SELECT 1 FROM community_profiles WHERE user_id = p_other)
    AND NOT community_blocked_between(p_me, p_other)
    AND NOT EXISTS (SELECT 1 FROM community_restrictions WHERE user_id = p_me AND until > now())
    AND CASE COALESCE((SELECT dm_from FROM community_settings WHERE user_id = p_other), 'everyone')
          WHEN 'everyone' THEN true
          WHEN 'following' THEN EXISTS (
            SELECT 1 FROM community_follows WHERE follower_id = p_other AND followee_id = p_me)
          ELSE false
        END;
$$;

--
-- Name: dm_inbox(); Type: FUNCTION; Schema: public; Owner: -
--

CREATE FUNCTION public.dm_inbox() RETURNS TABLE(thread_id uuid, other_id uuid, last_text text, last_at timestamp with time zone, last_from_me boolean, unread boolean, is_request boolean)
    LANGUAGE sql STABLE SECURITY DEFINER
    SET search_path TO 'public'
    AS $$
  SELECT t.id,
         CASE WHEN t.user_a = auth.uid() THEN t.user_b ELSE t.user_a END AS other_id,
         t.last_text, t.last_message_at, t.last_sender = auth.uid(),
         EXISTS (SELECT 1 FROM dm_messages m
                  WHERE m.thread_id = t.id AND m.sender_id <> auth.uid() AND m.read_at IS NULL),
         -- Tin chờ: người kia mở, mình chưa theo dõi họ và chưa trả lời câu nào.
         t.started_by <> auth.uid()
           AND NOT EXISTS (SELECT 1 FROM community_follows f
                            WHERE f.follower_id = auth.uid()
                              AND f.followee_id = CASE WHEN t.user_a = auth.uid() THEN t.user_b ELSE t.user_a END)
           AND NOT EXISTS (SELECT 1 FROM dm_messages m WHERE m.thread_id = t.id AND m.sender_id = auth.uid())
    FROM dm_threads t
   WHERE auth.uid() IN (t.user_a, t.user_b)
     AND t.last_message_at IS NOT NULL
     AND NOT community_blocked_between(t.user_a, t.user_b)
   ORDER BY t.last_message_at DESC
   LIMIT 200;
$$;

--
-- Name: dm_mark_read(uuid); Type: FUNCTION; Schema: public; Owner: -
--

CREATE FUNCTION public.dm_mark_read(p_thread uuid) RETURNS void
    LANGUAGE sql SECURITY DEFINER
    SET search_path TO 'public'
    AS $$
  UPDATE dm_messages m SET read_at = now()
   WHERE m.thread_id = p_thread AND m.sender_id <> auth.uid() AND m.read_at IS NULL
     AND EXISTS (SELECT 1 FROM dm_threads t WHERE t.id = p_thread AND auth.uid() IN (t.user_a, t.user_b));
$$;

--
-- Name: dm_messages_workout_guard(); Type: FUNCTION; Schema: public; Owner: -
--

CREATE FUNCTION public.dm_messages_workout_guard() RETURNS trigger
    LANGUAGE plpgsql
    SET search_path TO ''
    AS $$
BEGIN
  IF NEW.workout IS NOT NULL AND (jsonb_typeof(NEW.workout) <> 'object' OR octet_length(NEW.workout::text) > 2048) THEN
    RAISE EXCEPTION 'workout too large' USING ERRCODE = '22023';
  END IF;
  RETURN NEW;
END;
$$;

--
-- Name: dm_open(uuid); Type: FUNCTION; Schema: public; Owner: -
--

CREATE FUNCTION public.dm_open(p_other uuid) RETURNS uuid
    LANGUAGE plpgsql SECURITY DEFINER
    SET search_path TO 'public'
    AS $$
DECLARE
  v_me uuid := auth.uid();
  v_a uuid := LEAST(v_me, p_other);
  v_b uuid := GREATEST(v_me, p_other);
  v_id uuid;
BEGIN
  IF v_me IS NULL THEN RAISE EXCEPTION 'not signed in' USING ERRCODE = '42501'; END IF;
  SELECT id INTO v_id FROM dm_threads WHERE user_a = v_a AND user_b = v_b;
  IF v_id IS NOT NULL THEN
    IF community_blocked_between(v_me, p_other) THEN
      RAISE EXCEPTION 'blocked' USING ERRCODE = '42501';
    END IF;
    RETURN v_id;
  END IF;
  IF NOT dm_can_message(v_me, p_other) THEN
    RAISE EXCEPTION 'not allowed' USING ERRCODE = '42501';
  END IF;
  IF (SELECT count(*) FROM dm_threads WHERE started_by = v_me AND created_at > now() - interval '1 day') >= 20 THEN
    RAISE EXCEPTION 'too many new conversations' USING ERRCODE = 'P0001';
  END IF;
  INSERT INTO dm_threads (user_a, user_b, started_by) VALUES (v_a, v_b, v_me)
  ON CONFLICT (user_a, user_b) DO UPDATE SET user_a = EXCLUDED.user_a
  RETURNING id INTO v_id;
  RETURN v_id;
END;
$$;

SET default_tablespace = '';

SET default_table_access_method = heap;

--
-- Name: dm_messages; Type: TABLE; Schema: public; Owner: -
--

CREATE TABLE public.dm_messages (
    id uuid DEFAULT gen_random_uuid() NOT NULL,
    thread_id uuid NOT NULL,
    sender_id uuid NOT NULL,
    body text DEFAULT ''::text NOT NULL,
    workout jsonb,
    created_at timestamp with time zone DEFAULT now() NOT NULL,
    read_at timestamp with time zone,
    CONSTRAINT dm_messages_body_check CHECK ((char_length(body) <= 1000)),
    CONSTRAINT dm_messages_check CHECK (((char_length(btrim(body)) > 0) OR (workout IS NOT NULL)))
);

--
-- Name: dm_send(uuid, text, jsonb); Type: FUNCTION; Schema: public; Owner: -
--

CREATE FUNCTION public.dm_send(p_thread uuid, p_body text, p_workout jsonb DEFAULT NULL::jsonb) RETURNS public.dm_messages
    LANGUAGE plpgsql SECURITY DEFINER
    SET search_path TO 'public'
    AS $$
DECLARE
  v_me uuid := auth.uid();
  v_t dm_threads;
  v_other uuid;
  v_body text := btrim(COALESCE(p_body, ''));
  v_row dm_messages;
BEGIN
  IF v_me IS NULL THEN RAISE EXCEPTION 'not signed in' USING ERRCODE = '42501'; END IF;
  SELECT * INTO v_t FROM dm_threads WHERE id = p_thread;
  IF v_t.id IS NULL OR v_me NOT IN (v_t.user_a, v_t.user_b) THEN
    RAISE EXCEPTION 'no such conversation' USING ERRCODE = '42501';
  END IF;
  v_other := CASE WHEN v_t.user_a = v_me THEN v_t.user_b ELSE v_t.user_a END;
  IF community_blocked_between(v_me, v_other) THEN
    RAISE EXCEPTION 'blocked' USING ERRCODE = '42501';
  END IF;
  IF EXISTS (SELECT 1 FROM community_restrictions WHERE user_id = v_me AND until > now()) THEN
    RAISE EXCEPTION 'restricted' USING ERRCODE = '42501';
  END IF;
  IF v_body = '' AND p_workout IS NULL THEN RAISE EXCEPTION 'empty' USING ERRCODE = '22023'; END IF;
  IF char_length(v_body) > 1000 THEN v_body := left(v_body, 1000); END IF;
  IF (SELECT count(*) FROM dm_messages WHERE sender_id = v_me AND created_at > now() - interval '1 minute') >= 30 THEN
    RAISE EXCEPTION 'slow down' USING ERRCODE = 'P0001';
  END IF;
  INSERT INTO dm_messages (thread_id, sender_id, body, workout)
  VALUES (p_thread, v_me, v_body, p_workout)
  RETURNING * INTO v_row;
  UPDATE dm_threads
     SET last_message_at = v_row.created_at,
         last_text = CASE WHEN v_body <> '' THEN left(v_body, 140) ELSE COALESCE(p_workout->>'title', '') END,
         last_sender = v_me
   WHERE id = p_thread;
  RETURN v_row;
END;
$$;

--
-- Name: dm_threads_last_text_cap(); Type: FUNCTION; Schema: public; Owner: -
--

CREATE FUNCTION public.dm_threads_last_text_cap() RETURNS trigger
    LANGUAGE plpgsql
    SET search_path TO ''
    AS $$
BEGIN
  IF NEW.last_text IS NOT NULL AND char_length(NEW.last_text) > 140 THEN
    NEW.last_text := left(NEW.last_text, 140);
  END IF;
  RETURN NEW;
END;
$$;

--
-- Name: earn_mascot_coins(text, integer, text); Type: FUNCTION; Schema: public; Owner: -
--

CREATE FUNCTION public.earn_mascot_coins(p_ref_key text, p_amount integer, p_reason text DEFAULT ''::text) RETURNS integer
    LANGUAGE plpgsql SECURITY DEFINER
    SET search_path TO 'public'
    AS $$
BEGIN
  RETURN public.claim_quest_reward(p_ref_key, p_reason);
END;
$$;

--
-- Name: exercise_popularity(); Type: FUNCTION; Schema: public; Owner: -
--

CREATE FUNCTION public.exercise_popularity() RETURNS TABLE(exercise_key text, sessions bigint, users bigint)
    LANGUAGE sql STABLE SECURITY DEFINER
    SET search_path TO 'public'
    AS $$
  with picked as (
    select
      w.id as session_id,
      w.user_id,
      lower(regexp_replace(btrim(e->>'exerciseName'), '\s+', ' ', 'g')) as exercise_key
    from public.workout_sessions w
    cross join lateral jsonb_array_elements(
      case when jsonb_typeof(w.sets) = 'array' then w.sets else '[]'::jsonb end
    ) as e
    where w.date_time >= now() - interval '90 days'
      and jsonb_typeof(e) = 'object'
      and coalesce(e->>'warmup', 'false') <> 'true'
      and btrim(coalesce(e->>'exerciseName', '')) <> ''
  )
  select p.exercise_key, count(distinct p.session_id), count(distinct p.user_id)
  from picked p
  group by p.exercise_key
  having count(distinct p.user_id) >= 5
  order by 2 desc, 1
  limit 300
$$;

--
-- Name: app_feedback; Type: TABLE; Schema: public; Owner: -
--

CREATE TABLE public.app_feedback (
    id uuid NOT NULL,
    user_id uuid NOT NULL,
    kind text NOT NULL,
    message text NOT NULL,
    screen text,
    metric text,
    shown_value text,
    expected_value text,
    screenshot_path text,
    app_version text,
    os text,
    device text,
    locale text,
    status text DEFAULT 'new'::text NOT NULL,
    admin_note text,
    created_at timestamp with time zone DEFAULT now() NOT NULL,
    updated_at timestamp with time zone DEFAULT now() NOT NULL,
    CONSTRAINT app_feedback_admin_note_check CHECK ((char_length(admin_note) <= 2000)),
    CONSTRAINT app_feedback_app_version_check CHECK ((char_length(app_version) <= 40)),
    CONSTRAINT app_feedback_check CHECK (((screenshot_path IS NULL) OR (screenshot_path ~~ ((user_id)::text || '/%'::text)))),
    CONSTRAINT app_feedback_device_check CHECK ((char_length(device) <= 60)),
    CONSTRAINT app_feedback_expected_value_check CHECK ((char_length(expected_value) <= 80)),
    CONSTRAINT app_feedback_kind_check CHECK ((kind = ANY (ARRAY['problem'::text, 'idea'::text, 'metric'::text]))),
    CONSTRAINT app_feedback_locale_check CHECK ((char_length(locale) <= 20)),
    CONSTRAINT app_feedback_message_check CHECK (((char_length(btrim(message)) >= 5) AND (char_length(btrim(message)) <= 2000))),
    CONSTRAINT app_feedback_metric_check CHECK ((char_length(metric) <= 80)),
    CONSTRAINT app_feedback_os_check CHECK ((char_length(os) <= 40)),
    CONSTRAINT app_feedback_screen_check CHECK ((char_length(screen) <= 80)),
    CONSTRAINT app_feedback_screenshot_path_check CHECK ((char_length(screenshot_path) <= 200)),
    CONSTRAINT app_feedback_shown_value_check CHECK ((char_length(shown_value) <= 80)),
    CONSTRAINT app_feedback_status_check CHECK ((status = ANY (ARRAY['new'::text, 'in_progress'::text, 'done'::text, 'wontfix'::text])))
);

--
-- Name: feedback_row_json(public.app_feedback); Type: FUNCTION; Schema: public; Owner: -
--

CREATE FUNCTION public.feedback_row_json(f public.app_feedback) RETURNS jsonb
    LANGUAGE sql IMMUTABLE
    SET search_path TO 'public'
    AS $$
  SELECT jsonb_build_object(
    'id', f.id, 'user_id', f.user_id, 'kind', f.kind, 'message', f.message,
    'screen', f.screen, 'metric', f.metric, 'shown_value', f.shown_value,
    'expected_value', f.expected_value, 'screenshot_path', f.screenshot_path,
    'app_version', f.app_version, 'os', f.os, 'device', f.device, 'locale', f.locale,
    'status', f.status, 'admin_note', f.admin_note,
    'created_at', f.created_at, 'updated_at', f.updated_at)
$$;

--
-- Name: fetch_ai_operation_result(uuid, uuid); Type: FUNCTION; Schema: public; Owner: -
--

CREATE FUNCTION public.fetch_ai_operation_result(p_user_id uuid, p_reservation_id uuid) RETURNS TABLE(state text, body_ciphertext bytea, body_sha256 text, key_id text)
    LANGUAGE plpgsql STABLE SECURITY DEFINER
    SET search_path TO 'public'
    AS $$
DECLARE
  v_res public.ai_operation_results%ROWTYPE;
  v_status TEXT;
BEGIN
  SELECT * INTO v_res FROM public.ai_operation_results o
   WHERE o.reservation_id = p_reservation_id AND o.user_id = p_user_id
     AND o.expires_at > now();
  IF FOUND THEN
    RETURN QUERY SELECT 'ready'::TEXT, v_res.body_ciphertext, v_res.body_sha256, v_res.key_id;
    RETURN;
  END IF;
  SELECT r.status INTO v_status FROM public.ai_credit_reservations r
   WHERE r.id = p_reservation_id AND r.user_id = p_user_id;
  RETURN QUERY SELECT CASE WHEN v_status = 'reserved' THEN 'in_progress' ELSE 'gone' END::TEXT,
                      NULL::BYTEA, NULL::TEXT, NULL::TEXT;
END;
$$;

--
-- Name: handle_new_user(); Type: FUNCTION; Schema: public; Owner: -
--

CREATE FUNCTION public.handle_new_user() RETURNS trigger
    LANGUAGE plpgsql SECURITY DEFINER
    SET search_path TO 'public'
    AS $$
BEGIN
  INSERT INTO public.profiles (user_id, name)
  VALUES (NEW.id, COALESCE(NEW.raw_user_meta_data->>'name', ''));
  RETURN NEW;
END;
$$;

--
-- Name: mark_ai_provider_attempt_dispatching(uuid, uuid); Type: FUNCTION; Schema: public; Owner: -
--

CREATE FUNCTION public.mark_ai_provider_attempt_dispatching(p_attempt_id uuid, p_user_id uuid) RETURNS text
    LANGUAGE plpgsql SECURITY DEFINER
    SET search_path TO 'public'
    AS $$
DECLARE
  v_attempt public.ai_credit_provider_attempts%ROWTYPE;
BEGIN
  SELECT * INTO v_attempt
    FROM public.ai_credit_provider_attempts
   WHERE id = p_attempt_id AND user_id = p_user_id
   FOR UPDATE;
  IF NOT FOUND THEN RETURN 'not_found'; END IF;
  IF v_attempt.dispatch_state = 'dispatching' THEN RETURN 'duplicate'; END IF;
  IF v_attempt.dispatch_state <> 'created' THEN RETURN 'conflict'; END IF;
  UPDATE public.ai_credit_provider_attempts
     SET dispatch_state = 'dispatching', dispatched_at = now(), updated_at = now()
   WHERE id = p_attempt_id;
  RETURN 'dispatching';
END;
$$;

--
-- Name: mascot_inventory_item_is_fixed(); Type: FUNCTION; Schema: public; Owner: -
--

CREATE FUNCTION public.mascot_inventory_item_is_fixed() RETURNS trigger
    LANGUAGE plpgsql
    SET search_path TO ''
    AS $$
BEGIN
  IF NEW.item_key IS DISTINCT FROM OLD.item_key THEN
    RAISE EXCEPTION 'item_key cannot be changed';
  END IF;
  IF NEW.user_id IS DISTINCT FROM OLD.user_id THEN
    RAISE EXCEPTION 'user_id cannot be changed';
  END IF;
  RETURN NEW;
END;
$$;

--
-- Name: mascot_transactions_reason_cap(); Type: FUNCTION; Schema: public; Owner: -
--

CREATE FUNCTION public.mascot_transactions_reason_cap() RETURNS trigger
    LANGUAGE plpgsql
    SET search_path TO ''
    AS $$
BEGIN
  IF NEW.reason IS NOT NULL AND char_length(NEW.reason) > 500 THEN
    NEW.reason := left(NEW.reason, 500);
  END IF;
  RETURN NEW;
END;
$$;

--
-- Name: mascot_wallet(); Type: FUNCTION; Schema: public; Owner: -
--

CREATE FUNCTION public.mascot_wallet() RETURNS jsonb
    LANGUAGE sql STABLE SECURITY DEFINER
    SET search_path TO 'public'
    AS $_$
  WITH t AS (
    SELECT amount, ref_key FROM public.mascot_transactions WHERE user_id = auth.uid()
  ),
  cls AS (
    SELECT CASE
      WHEN ref_key ~ '^d:\d{4}-\d{2}-\d{2}:.+$' THEN 'd:2000-01-03:' || substring(ref_key FROM 14)
      WHEN ref_key LIKE 'ch:%' THEN 'ch:' || split_part(ref_key, ':', 2) || ':2000-01-03:xp'
      WHEN ref_key LIKE 'set:%' THEN ref_key
      WHEN ref_key LIKE 'w:%' THEN 'w:xp'
    END AS k
    FROM t
  )
  SELECT jsonb_build_object(
    'balance', COALESCE((SELECT sum(amount) FROM t), 0),
    'xp', COALESCE((
      SELECT jsonb_agg(jsonb_build_object('key', k, 'n', n) ORDER BY k)
      FROM (SELECT k, count(*) AS n FROM cls WHERE k IS NOT NULL GROUP BY k) g), '[]'::jsonb),
    'claimed', COALESCE((
      SELECT jsonb_agg(ref_key ORDER BY ref_key) FROM t
      WHERE ref_key IS NOT NULL AND (
        -- KOA-T54 (1): chỉ khoá một lần app thật sự hỏi "nhận chưa" (`welcome`, `x:`, `set:`); `clean:`, `buy:`,
        -- `freeze:`, `cc:`… không ai hỏi qua đây và làm tập này phình theo tuổi tài khoản.
        ref_key = 'welcome' OR ref_key LIKE 'x:%' OR ref_key LIKE 'set:%'
        -- khoá ngày / tuần không đúng hình dạng (khoá cũ) vẫn coi như khoá một lần, như trước
        OR ((ref_key LIKE 'd:%' OR ref_key LIKE 'ch:%')
            AND NOT (ref_key ~ '^d:\d{4}-\d{2}-\d{2}:' OR ref_key ~ '^ch:[^:]*:\d{4}-\d{2}-\d{2}:'))
        -- ngày hỏng trong khoá cũ (trước luật hình dạng khoá) thì coi như khoá một lần,
        -- không ép kiểu để cả lượt đọc không hỏng vì một dòng
        OR (ref_key ~ '^d:\d{4}-\d{2}-\d{2}:' AND (NOT pg_input_is_valid(substring(ref_key FROM 3 FOR 10), 'date')
            OR substring(ref_key FROM 3 FOR 10)::date >= (now() AT TIME ZONE 'UTC')::date - 7))
        OR (ref_key ~ '^ch:[^:]*:\d{4}-\d{2}-\d{2}:' AND (NOT pg_input_is_valid(split_part(ref_key, ':', 3), 'date')
            OR split_part(ref_key, ':', 3)::date >= (now() AT TIME ZONE 'UTC')::date - 28)))), '[]'::jsonb)
  );
$_$;

--
-- Name: mod_appeals(text, integer); Type: FUNCTION; Schema: public; Owner: -
--

CREATE FUNCTION public.mod_appeals(p_status text DEFAULT 'open'::text, p_limit integer DEFAULT 50) RETURNS jsonb
    LANGUAGE plpgsql STABLE SECURITY DEFINER
    SET search_path TO 'public'
    AS $$
DECLARE
  v_actor uuid := public.moderation_require(false);
BEGIN
  IF p_status NOT IN ('open', 'restored', 'upheld') THEN
    RAISE EXCEPTION 'status must be open, restored or upheld' USING ERRCODE = '22023';
  END IF;
  RETURN coalesce((
    SELECT jsonb_agg(jsonb_build_object(
      'id', q.id, 'status', q.status, 'message', q.message, 'created_at', q.created_at, 'decided_at', q.decided_at,
      'target_type', CASE WHEN q.post_id IS NOT NULL THEN 'post' ELSE 'comment' END,
      'target_id', coalesce(q.post_id, q.comment_id),
      'excerpt', coalesce((SELECT left(p.caption, 160) FROM community_posts p WHERE p.id = q.post_id),
                          (SELECT left(c.body, 160) FROM community_comments c WHERE c.id = q.comment_id)),
      'reports', (SELECT count(DISTINCT r.reporter_id) FROM community_reports r
                   WHERE coalesce(r.post_id, r.comment_id) = coalesce(q.post_id, q.comment_id)),
      'author', (SELECT jsonb_build_object('user_id', cp.user_id, 'handle', cp.handle, 'display_name', cp.display_name)
                   FROM community_profiles cp WHERE cp.user_id = q.requester_id))
      ORDER BY q.created_at)
    FROM (SELECT * FROM community_review_requests WHERE status = p_status
           ORDER BY created_at LIMIT greatest(1, least(coalesce(p_limit, 50), 200))) q), '[]'::jsonb);
END;
$$;

--
-- Name: mod_dashboard(); Type: FUNCTION; Schema: public; Owner: -
--

CREATE FUNCTION public.mod_dashboard() RETURNS jsonb
    LANGUAGE plpgsql STABLE SECURITY DEFINER
    SET search_path TO 'public'
    AS $$
DECLARE
  v_actor uuid := public.moderation_require(false);
BEGIN
  RETURN jsonb_build_object(
    'pending_reports', (SELECT count(*) FROM (
        SELECT DISTINCT coalesce(post_id, comment_id) FROM community_reports
         WHERE status = 'open' AND num_nonnulls(post_id, comment_id) = 1) x),
    'pending_appeals', (SELECT count(*) FROM community_review_requests WHERE status = 'open'),
    'hidden_posts', (SELECT count(*) FROM community_posts WHERE hidden AND removed_at IS NULL),
    'hidden_comments', (SELECT count(*) FROM community_comments WHERE hidden AND removed_at IS NULL),
    'removed_posts', (SELECT count(*) FROM community_posts WHERE removed_at IS NOT NULL),
    'reports_today', (SELECT count(*) FROM community_reports WHERE created_at >= date_trunc('day', now())),
    'recent', coalesce((
      SELECT jsonb_agg(jsonb_build_object(
               'id', a.id, 'action', a.action, 'target_type', a.target_type, 'target_id', a.target_id,
               'reason', a.reason, 'created_at', a.created_at, 'actor_role', a.actor_role,
               'actor', (SELECT jsonb_build_object('user_id', cp.user_id, 'handle', cp.handle, 'display_name', cp.display_name)
                           FROM community_profiles cp WHERE cp.user_id = a.actor_id))
             ORDER BY a.id DESC)
        FROM (SELECT * FROM moderation_audit_log ORDER BY id DESC LIMIT 10) a), '[]'::jsonb)
  );
END;
$$;

--
-- Name: mod_decide_appeal(uuid, boolean, text); Type: FUNCTION; Schema: public; Owner: -
--

CREATE FUNCTION public.mod_decide_appeal(p_appeal uuid, p_approve boolean, p_reason text) RETURNS void
    LANGUAGE plpgsql SECURITY DEFINER
    SET search_path TO 'public'
    AS $$
DECLARE
  v_actor uuid := public.moderation_require(false);
  q community_review_requests%ROWTYPE;
  v_type text;
  v_id uuid;
  t record;
  n integer;
BEGIN
  IF p_approve IS NULL THEN
    RAISE EXCEPTION 'p_approve is required' USING ERRCODE = '22023';
  END IF;
  SELECT * INTO q FROM community_review_requests WHERE id = p_appeal FOR UPDATE;
  IF NOT FOUND THEN
    RAISE EXCEPTION 'appeal not found' USING ERRCODE = 'P0002';
  END IF;
  IF q.status <> 'open' THEN
    RAISE EXCEPTION 'appeal already decided' USING ERRCODE = '22023';
  END IF;
  v_type := CASE WHEN q.post_id IS NOT NULL THEN 'post' ELSE 'comment' END;
  v_id := coalesce(q.post_id, q.comment_id);
  t := public.moderation_lock_target(v_type, v_id);
  IF p_approve THEN
    PERFORM public.moderation_apply(v_type, v_id, false, NULL);
    n := public.moderation_close_reports(v_type, v_id, 'dismissed');
    PERFORM public.moderation_close_appeals(v_type, v_id, ARRAY['open', 'upheld'], 'restored', v_actor);
  ELSE
    n := public.moderation_close_reports(v_type, v_id, 'actioned');
    PERFORM public.moderation_close_appeals(v_type, v_id, ARRAY['open'], 'upheld', v_actor);
  END IF;
  PERFORM public.moderation_log(v_actor, CASE WHEN p_approve THEN 'APPROVE_APPEAL' ELSE 'REJECT_APPEAL' END,
                                'appeal', p_appeal, p_reason,
                                jsonb_build_object('target_type', v_type, 'target_id', v_id, 'reports_closed', n));
  -- Người kháng nghị là tác giả (chỉ tác giả kháng nghị được nội dung của mình).
  BEGIN
    PERFORM public.moderation_notify(
      t.author_id, v_type, v_id, CASE WHEN p_approve THEN 'appeal_approved' ELSE 'appeal_rejected' END, p_reason);
  EXCEPTION WHEN OTHERS THEN NULL;
  END;
END;
$$;

--
-- Name: mod_dismiss(text, uuid, text); Type: FUNCTION; Schema: public; Owner: -
--

CREATE FUNCTION public.mod_dismiss(p_type text, p_id uuid, p_reason text) RETURNS integer
    LANGUAGE plpgsql SECURITY DEFINER
    SET search_path TO 'public'
    AS $$
DECLARE
  v_actor uuid := public.moderation_require(false);
  t record;
  n integer;
  v_reporters uuid[];
  v_r uuid;
BEGIN
  t := public.moderation_lock_target(p_type, p_id);
  IF t.hidden THEN
    RAISE EXCEPTION 'target is hidden: restore or remove it instead' USING ERRCODE = '22023';
  END IF;
  v_reporters := public.moderation_open_reporters(p_type, p_id);
  n := public.moderation_close_reports(p_type, p_id, 'dismissed');
  IF n = 0 THEN
    RAISE EXCEPTION 'no open reports' USING ERRCODE = '22023';
  END IF;
  PERFORM public.moderation_log(v_actor, 'DISMISS_REPORT', p_type, p_id, p_reason, jsonb_build_object('reports_dismissed', n));
  -- Tác giả không bị báo: nội dung của họ vẫn hiện, không có gì thay đổi với họ.
  FOREACH v_r IN ARRAY v_reporters LOOP
    BEGIN
      PERFORM public.moderation_notify(v_r, p_type, p_id, 'report_dismissed', p_reason);
    EXCEPTION WHEN OTHERS THEN NULL;
    END;
  END LOOP;
  RETURN n;
END;
$$;

--
-- Name: mod_hide(text, uuid, text); Type: FUNCTION; Schema: public; Owner: -
--

CREATE FUNCTION public.mod_hide(p_type text, p_id uuid, p_reason text) RETURNS void
    LANGUAGE plpgsql SECURITY DEFINER
    SET search_path TO 'public'
    AS $$
DECLARE
  v_actor uuid := public.moderation_require(false);
  t record;
  n integer;
  v_reporters uuid[];
  v_r uuid;
BEGIN
  t := public.moderation_lock_target(p_type, p_id);
  IF t.hidden THEN
    RAISE EXCEPTION 'already hidden' USING ERRCODE = '22023';
  END IF;
  v_reporters := public.moderation_open_reporters(p_type, p_id);
  PERFORM public.moderation_apply(p_type, p_id, true, NULL);
  n := public.moderation_close_reports(p_type, p_id, 'actioned');
  PERFORM public.moderation_log(v_actor, CASE p_type WHEN 'post' THEN 'HIDE_POST' ELSE 'HIDE_COMMENT' END,
                                p_type, p_id, p_reason, jsonb_build_object('reports_closed', n));
  BEGIN
    PERFORM public.moderation_notify(t.author_id, p_type, p_id, 'hidden', p_reason);
  EXCEPTION WHEN OTHERS THEN NULL;
  END;
  -- Ẩn đóng báo cáo thành `actioned` nên người báo nghe "đã xử lý" ở đây —
  -- khôi phục sau đó không còn báo cáo mở để tìm họ nữa.
  FOREACH v_r IN ARRAY v_reporters LOOP
    BEGIN
      PERFORM public.moderation_notify(v_r, p_type, p_id, 'report_actioned', p_reason);
    EXCEPTION WHEN OTHERS THEN NULL;
    END;
  END LOOP;
END;
$$;

--
-- Name: mod_remove(text, uuid, text); Type: FUNCTION; Schema: public; Owner: -
--

CREATE FUNCTION public.mod_remove(p_type text, p_id uuid, p_reason text) RETURNS void
    LANGUAGE plpgsql SECURITY DEFINER
    SET search_path TO 'public'
    AS $$
DECLARE
  v_actor uuid := public.moderation_require(false);
  t record;
  n integer;
  v_reporters uuid[];
  v_r uuid;
BEGIN
  -- Quyết định phá huỷ thì phải nói vì sao — lý do là thứ người đọc nhật ký cần.
  IF coalesce(btrim(p_reason), '') = '' THEN
    RAISE EXCEPTION 'a reason is required to remove content' USING ERRCODE = '22023';
  END IF;
  t := public.moderation_lock_target(p_type, p_id);
  IF t.removed THEN
    RAISE EXCEPTION 'already removed' USING ERRCODE = '22023';
  END IF;
  v_reporters := public.moderation_open_reporters(p_type, p_id);
  PERFORM public.moderation_apply(p_type, p_id, true, v_actor);
  n := public.moderation_close_reports(p_type, p_id, 'actioned');
  PERFORM public.moderation_close_appeals(p_type, p_id, ARRAY['open'], 'upheld', v_actor);
  PERFORM public.moderation_log(v_actor, CASE p_type WHEN 'post' THEN 'REMOVE_POST' ELSE 'REMOVE_COMMENT' END,
                                p_type, p_id, p_reason, jsonb_build_object('reports_closed', n));
  BEGIN
    PERFORM public.moderation_notify(t.author_id, p_type, p_id, 'removed', p_reason);
  EXCEPTION WHEN OTHERS THEN NULL;
  END;
  FOREACH v_r IN ARRAY v_reporters LOOP
    BEGIN
      PERFORM public.moderation_notify(v_r, p_type, p_id, 'report_actioned', p_reason);
    EXCEPTION WHEN OTHERS THEN NULL;
    END;
  END LOOP;
END;
$$;

--
-- Name: mod_reports(text, integer); Type: FUNCTION; Schema: public; Owner: -
--

CREATE FUNCTION public.mod_reports(p_status text DEFAULT 'open'::text, p_limit integer DEFAULT 50) RETURNS jsonb
    LANGUAGE plpgsql STABLE SECURITY DEFINER
    SET search_path TO 'public'
    AS $$
DECLARE
  v_actor uuid := public.moderation_require(false);
BEGIN
  IF p_status NOT IN ('open', 'actioned', 'dismissed') THEN
    RAISE EXCEPTION 'status must be open, actioned or dismissed' USING ERRCODE = '22023';
  END IF;
  RETURN coalesce((
    SELECT jsonb_agg(row ORDER BY (row->>'last_at') DESC)
    FROM (
      SELECT jsonb_build_object(
        'target_type', g.target_type,
        'target_id', g.target_id,
        'report_count', g.n,
        'counted_count', (SELECT count(DISTINCT r3.reporter_id) FROM community_reports r3
                           WHERE r3.status = p_status AND r3.counted AND coalesce(r3.post_id, r3.comment_id) = g.target_id),
        'reasons', (SELECT jsonb_object_agg(x.reason, x.n) FROM (
                      SELECT r2.reason, count(DISTINCT r2.reporter_id) AS n FROM community_reports r2
                       WHERE r2.status = p_status AND coalesce(r2.post_id, r2.comment_id) = g.target_id
                       GROUP BY r2.reason) x),
        'last_at', g.last_at,
        'target', CASE g.target_type
          WHEN 'post' THEN (SELECT jsonb_build_object('kind', p.kind, 'caption', left(p.caption, 160), 'hidden', p.hidden,
                                   'removed', p.removed_at IS NOT NULL, 'author_id', p.author_id, 'created_at', p.created_at)
                              FROM community_posts p WHERE p.id = g.target_id)
          ELSE (SELECT jsonb_build_object('body', left(c.body, 160), 'post_id', c.post_id, 'hidden', c.hidden,
                       'removed', c.removed_at IS NOT NULL, 'author_id', c.author_id, 'created_at', c.created_at)
                  FROM community_comments c WHERE c.id = g.target_id) END,
        'author', (SELECT jsonb_build_object('user_id', cp.user_id, 'handle', cp.handle, 'display_name', cp.display_name)
                     FROM community_profiles cp
                    WHERE cp.user_id = coalesce(
                      (SELECT p.author_id FROM community_posts p WHERE p.id = g.target_id),
                      (SELECT c.author_id FROM community_comments c WHERE c.id = g.target_id))),
        'appeal', (SELECT jsonb_build_object('id', q.id, 'status', q.status, 'created_at', q.created_at)
                     FROM community_review_requests q
                    WHERE coalesce(q.post_id, q.comment_id) = g.target_id
                    ORDER BY q.created_at DESC LIMIT 1)
      ) AS row
      FROM (
        SELECT CASE WHEN r.post_id IS NOT NULL THEN 'post' ELSE 'comment' END AS target_type,
               coalesce(r.post_id, r.comment_id) AS target_id,
               count(DISTINCT r.reporter_id) AS n,
               max(r.created_at) AS last_at
          FROM community_reports r
         WHERE r.status = p_status AND num_nonnulls(r.post_id, r.comment_id) = 1
         GROUP BY 1, 2
         ORDER BY max(r.created_at) DESC
         LIMIT greatest(1, least(coalesce(p_limit, 50), 200))
      ) g
    ) s), '[]'::jsonb);
END;
$$;

--
-- Name: mod_restore(text, uuid, text); Type: FUNCTION; Schema: public; Owner: -
--

CREATE FUNCTION public.mod_restore(p_type text, p_id uuid, p_reason text) RETURNS void
    LANGUAGE plpgsql SECURITY DEFINER
    SET search_path TO 'public'
    AS $$
DECLARE
  v_actor uuid := public.moderation_require(false);
  t record;
  n integer;
  v_reporters uuid[];
  v_r uuid;
BEGIN
  t := public.moderation_lock_target(p_type, p_id);
  IF NOT t.hidden THEN
    RAISE EXCEPTION 'not hidden' USING ERRCODE = '22023';
  END IF;
  -- Gỡ là quyết định cuối: chỉ admin hoàn tác.
  IF t.removed AND public.app_role_of(v_actor) <> 'admin' THEN
    RAISE EXCEPTION 'forbidden: only an admin can restore removed content' USING ERRCODE = '42501';
  END IF;
  v_reporters := public.moderation_open_reporters(p_type, p_id);
  PERFORM public.moderation_apply(p_type, p_id, false, NULL);
  n := public.moderation_close_reports(p_type, p_id, 'dismissed');
  PERFORM public.moderation_close_appeals(p_type, p_id, ARRAY['open', 'upheld'], 'restored', v_actor);
  PERFORM public.moderation_log(v_actor, CASE p_type WHEN 'post' THEN 'RESTORE_POST' ELSE 'RESTORE_COMMENT' END,
                                p_type, p_id, p_reason, jsonb_build_object('reports_dismissed', n, 'was_removed', t.removed));
  BEGIN
    PERFORM public.moderation_notify(t.author_id, p_type, p_id, 'restored', p_reason);
  EXCEPTION WHEN OTHERS THEN NULL;
  END;
  FOREACH v_r IN ARRAY v_reporters LOOP
    BEGIN
      PERFORM public.moderation_notify(v_r, p_type, p_id, 'report_dismissed', p_reason);
    EXCEPTION WHEN OTHERS THEN NULL;
    END;
  END LOOP;
END;
$$;

--
-- Name: mod_restrict(uuid, integer, text); Type: FUNCTION; Schema: public; Owner: -
--

CREATE FUNCTION public.mod_restrict(p_user uuid, p_hours integer, p_reason text) RETURNS timestamp with time zone
    LANGUAGE plpgsql SECURITY DEFINER
    SET search_path TO 'public'
    AS $$
DECLARE
  v_actor uuid := public.moderation_require(false);
  v_until timestamptz;
BEGIN
  IF p_hours IS NULL OR p_hours < 1 OR p_hours > 720 THEN
    RAISE EXCEPTION 'hours must be between 1 and 720' USING ERRCODE = '22023';
  END IF;
  IF coalesce(btrim(p_reason), '') = '' THEN
    RAISE EXCEPTION 'a reason is required' USING ERRCODE = '22023';
  END IF;
  IF p_user = v_actor THEN
    RAISE EXCEPTION 'you cannot restrict yourself' USING ERRCODE = '22023';
  END IF;
  IF NOT EXISTS (SELECT 1 FROM auth.users WHERE id = p_user) THEN
    RAISE EXCEPTION 'user not found' USING ERRCODE = 'P0002';
  END IF;
  IF public.app_role_of(p_user) IN ('moderator', 'admin') THEN
    RAISE EXCEPTION 'cannot restrict a staff account — change its role first' USING ERRCODE = '22023';
  END IF;
  v_until := now() + make_interval(hours => p_hours);
  INSERT INTO public.community_restrictions (user_id, until, reason, created_by)
  VALUES (p_user, v_until, btrim(p_reason), v_actor)
  ON CONFLICT (user_id) DO UPDATE SET until = EXCLUDED.until, reason = EXCLUDED.reason,
                                      created_by = EXCLUDED.created_by, created_at = now();
  PERFORM public.moderation_log(v_actor, 'RESTRICT_USER', 'user', p_user, p_reason,
                                jsonb_build_object('hours', p_hours, 'until', v_until));
  RETURN v_until;
END;
$$;

--
-- Name: mod_target(text, uuid); Type: FUNCTION; Schema: public; Owner: -
--

CREATE FUNCTION public.mod_target(p_type text, p_id uuid) RETURNS jsonb
    LANGUAGE plpgsql STABLE SECURITY DEFINER
    SET search_path TO 'public'
    AS $$
DECLARE
  v_actor uuid := public.moderation_require(false);
  v_target jsonb;
  v_author uuid;
BEGIN
  IF p_type = 'post' THEN
    SELECT jsonb_build_object('id', p.id, 'kind', p.kind, 'caption', p.caption, 'payload', p.payload,
             'visibility', p.visibility, 'hidden', p.hidden, 'removed_at', p.removed_at,
             'like_count', p.like_count, 'comment_count', p.comment_count, 'created_at', p.created_at), p.author_id
      INTO v_target, v_author FROM community_posts p WHERE p.id = p_id;
  ELSIF p_type = 'comment' THEN
    SELECT jsonb_build_object('id', c.id, 'body', c.body, 'post_id', c.post_id, 'hidden', c.hidden,
             'removed_at', c.removed_at, 'created_at', c.created_at), c.author_id
      INTO v_target, v_author FROM community_comments c WHERE c.id = p_id;
  ELSE
    RAISE EXCEPTION 'target type must be post or comment' USING ERRCODE = '22023';
  END IF;
  IF v_target IS NULL THEN
    RAISE EXCEPTION 'target not found' USING ERRCODE = 'P0002';
  END IF;
  RETURN jsonb_build_object(
    'type', p_type,
    'target', v_target,
    'author', (SELECT jsonb_build_object('user_id', cp.user_id, 'handle', cp.handle, 'display_name', cp.display_name,
                        'role', public.app_role_of(cp.user_id))
                 FROM community_profiles cp WHERE cp.user_id = v_author),
    -- Dải lịch sử tác giả (nghiên cứu 17/11, mẫu 4: 84% người kiểm duyệt rời
    -- hàng đợi để xem lịch sử — đặt nó ngay trên màn chi tiết). Cùng truy vấn
    -- với `admin_users`.
    'author_stats', jsonb_build_object(
      'posts', (SELECT count(*) FROM community_posts p WHERE p.author_id = v_author),
      'hidden_posts', (SELECT count(*) FROM community_posts p WHERE p.author_id = v_author AND p.hidden AND p.removed_at IS NULL),
      'removed_posts', (SELECT count(*) FROM community_posts p WHERE p.author_id = v_author AND p.removed_at IS NOT NULL),
      'open_reports_against', (SELECT count(*) FROM community_reports r
                                LEFT JOIN community_posts p ON p.id = r.post_id
                                LEFT JOIN community_comments c ON c.id = r.comment_id
                                WHERE r.status = 'open' AND coalesce(p.author_id, c.author_id) = v_author),
      'reports_filed', (SELECT count(*) FROM community_reports r WHERE r.reporter_id = v_author)),
    -- Tạm khoá đăng đang còn hiệu lực (như `mod_user_restriction`): `null` khi
    -- không bị khoá — màn chi tiết không cần gọi thêm.
    'restriction', (SELECT jsonb_build_object('until', r.until, 'reason', r.reason, 'created_at', r.created_at)
                      FROM public.community_restrictions r WHERE r.user_id = v_author AND r.until > now()),
    'reports', coalesce((SELECT jsonb_agg(jsonb_build_object(
                 'id', r.id, 'reason', r.reason, 'note', r.note, 'status', r.status, 'created_at', r.created_at,
                 'counted', r.counted,
                 'reporter', (SELECT jsonb_build_object('user_id', cp.user_id, 'handle', cp.handle)
                                FROM community_profiles cp WHERE cp.user_id = r.reporter_id))
                 ORDER BY r.created_at DESC)
               FROM community_reports r
               WHERE (p_type = 'post' AND r.post_id = p_id) OR (p_type = 'comment' AND r.comment_id = p_id)), '[]'::jsonb),
    'appeals', coalesce((SELECT jsonb_agg(jsonb_build_object(
                 'id', q.id, 'status', q.status, 'message', q.message, 'created_at', q.created_at,
                 'decided_at', q.decided_at, 'decided_by', q.decided_by)
                 ORDER BY q.created_at DESC)
               FROM community_review_requests q
               WHERE (p_type = 'post' AND q.post_id = p_id) OR (p_type = 'comment' AND q.comment_id = p_id)), '[]'::jsonb),
    'history', coalesce((SELECT jsonb_agg(jsonb_build_object(
                 'id', a.id, 'action', a.action, 'reason', a.reason, 'actor_role', a.actor_role, 'created_at', a.created_at,
                 'actor', (SELECT jsonb_build_object('user_id', cp.user_id, 'handle', cp.handle)
                             FROM community_profiles cp WHERE cp.user_id = a.actor_id))
                 ORDER BY a.id DESC)
               FROM moderation_audit_log a
               WHERE (a.target_type = p_type AND a.target_id = p_id)
                  OR (a.target_type = 'appeal' AND a.metadata->>'target_id' = p_id::text)), '[]'::jsonb)
  );
END;
$$;

--
-- Name: mod_unrestrict(uuid, text); Type: FUNCTION; Schema: public; Owner: -
--

CREATE FUNCTION public.mod_unrestrict(p_user uuid, p_reason text) RETURNS void
    LANGUAGE plpgsql SECURITY DEFINER
    SET search_path TO 'public'
    AS $$
DECLARE
  v_actor uuid := public.moderation_require(false);
BEGIN
  DELETE FROM public.community_restrictions WHERE user_id = p_user AND until > now();
  IF NOT FOUND THEN
    RAISE EXCEPTION 'user is not restricted' USING ERRCODE = '22023';
  END IF;
  PERFORM public.moderation_log(v_actor, 'UNRESTRICT_USER', 'user', p_user, p_reason, '{}'::jsonb);
END;
$$;

--
-- Name: mod_user_restriction(uuid); Type: FUNCTION; Schema: public; Owner: -
--

CREATE FUNCTION public.mod_user_restriction(p_user uuid) RETURNS jsonb
    LANGUAGE plpgsql STABLE SECURITY DEFINER
    SET search_path TO 'public'
    AS $$
DECLARE
  v_actor uuid := public.moderation_require(false);
BEGIN
  RETURN (SELECT jsonb_build_object('until', r.until, 'reason', r.reason, 'created_at', r.created_at)
          FROM public.community_restrictions r WHERE r.user_id = p_user AND r.until > now());
END;
$$;

--
-- Name: moderation_apply(text, uuid, boolean, uuid); Type: FUNCTION; Schema: public; Owner: -
--

CREATE FUNCTION public.moderation_apply(p_type text, p_id uuid, p_hidden boolean, p_removed_by uuid) RETURNS void
    LANGUAGE plpgsql SECURITY DEFINER
    SET search_path TO 'public'
    AS $$
BEGIN
  IF p_type = 'post' THEN
    UPDATE community_posts SET hidden = p_hidden,
      removed_at = CASE WHEN p_removed_by IS NULL THEN NULL ELSE now() END, removed_by = p_removed_by
    WHERE id = p_id;
  ELSE
    UPDATE community_comments SET hidden = p_hidden,
      removed_at = CASE WHEN p_removed_by IS NULL THEN NULL ELSE now() END, removed_by = p_removed_by
    WHERE id = p_id;
  END IF;
END;
$$;

--
-- Name: moderation_audit_immutable(); Type: FUNCTION; Schema: public; Owner: -
--

CREATE FUNCTION public.moderation_audit_immutable() RETURNS trigger
    LANGUAGE plpgsql
    SET search_path TO ''
    AS $$
BEGIN
  RAISE EXCEPTION 'moderation_audit_log is append-only' USING ERRCODE = '42501';
END;
$$;

--
-- Name: moderation_close_appeals(text, uuid, text[], text, uuid); Type: FUNCTION; Schema: public; Owner: -
--

CREATE FUNCTION public.moderation_close_appeals(p_type text, p_id uuid, p_from text[], p_to text, p_actor uuid) RETURNS void
    LANGUAGE sql SECURITY DEFINER
    SET search_path TO 'public'
    AS $$
  UPDATE community_review_requests SET status = p_to, decided_by = p_actor, decided_at = now()
  WHERE status = ANY (p_from)
    AND ((p_type = 'post' AND post_id = p_id) OR (p_type = 'comment' AND comment_id = p_id))
$$;

--
-- Name: moderation_close_reports(text, uuid, text); Type: FUNCTION; Schema: public; Owner: -
--

CREATE FUNCTION public.moderation_close_reports(p_type text, p_id uuid, p_status text) RETURNS integer
    LANGUAGE plpgsql SECURITY DEFINER
    SET search_path TO 'public'
    AS $$
DECLARE
  n integer;
BEGIN
  UPDATE community_reports SET status = p_status
  WHERE status = 'open'
    AND ((p_type = 'post' AND post_id = p_id) OR (p_type = 'comment' AND comment_id = p_id));
  GET DIAGNOSTICS n = ROW_COUNT;
  RETURN n;
END;
$$;

--
-- Name: moderation_lock_target(text, uuid); Type: FUNCTION; Schema: public; Owner: -
--

CREATE FUNCTION public.moderation_lock_target(p_type text, p_id uuid, OUT hidden boolean, OUT removed boolean, OUT author_id uuid) RETURNS record
    LANGUAGE plpgsql SECURITY DEFINER
    SET search_path TO 'public'
    AS $$
BEGIN
  IF p_type = 'post' THEN
    SELECT p.hidden, p.removed_at IS NOT NULL, p.author_id INTO hidden, removed, author_id
    FROM community_posts p WHERE p.id = p_id FOR UPDATE;
  ELSIF p_type = 'comment' THEN
    SELECT c.hidden, c.removed_at IS NOT NULL, c.author_id INTO hidden, removed, author_id
    FROM community_comments c WHERE c.id = p_id FOR UPDATE;
  ELSE
    RAISE EXCEPTION 'target type must be post or comment' USING ERRCODE = '22023';
  END IF;
  IF author_id IS NULL THEN
    RAISE EXCEPTION 'target not found' USING ERRCODE = 'P0002';
  END IF;
END;
$$;

--
-- Name: moderation_log(uuid, text, text, uuid, text, jsonb); Type: FUNCTION; Schema: public; Owner: -
--

CREATE FUNCTION public.moderation_log(p_actor uuid, p_action text, p_type text, p_id uuid, p_reason text, p_meta jsonb DEFAULT '{}'::jsonb) RETURNS void
    LANGUAGE sql SECURITY DEFINER
    SET search_path TO 'public'
    AS $$
  INSERT INTO public.moderation_audit_log (actor_id, actor_role, action, target_type, target_id, reason, metadata)
  VALUES (p_actor,
          CASE WHEN p_actor IS NULL THEN 'system' ELSE public.app_role_of(p_actor) END,
          p_action, p_type, p_id, coalesce(btrim(p_reason), ''), coalesce(p_meta, '{}'::jsonb))
$$;

--
-- Name: moderation_notify(uuid, text, uuid, text, text); Type: FUNCTION; Schema: public; Owner: -
--

CREATE FUNCTION public.moderation_notify(p_user uuid, p_type text, p_id uuid, p_outcome text, p_reason text) RETURNS void
    LANGUAGE plpgsql SECURITY DEFINER
    SET search_path TO 'public'
    AS $$
DECLARE
  v_post uuid;
BEGIN
  IF p_user IS NULL OR p_user = auth.uid() THEN
    RETURN;
  END IF;
  IF p_type = 'post' THEN
    v_post := p_id;
  ELSE
    SELECT post_id INTO v_post FROM public.community_comments WHERE id = p_id;
  END IF;
  IF v_post IS NULL THEN
    RETURN;
  END IF;
  INSERT INTO public.community_notifications (user_id, actor_id, kind, post_id, payload)
  VALUES (p_user, NULL, 'moderation', v_post,
          jsonb_build_object(
            'outcome', p_outcome,
            'reason', coalesce(p_reason, ''),
            'target_type', p_type,
            'comment_id', CASE WHEN p_type = 'comment' THEN p_id::text ELSE NULL END));
END;
$$;

--
-- Name: moderation_open_reporters(text, uuid); Type: FUNCTION; Schema: public; Owner: -
--

CREATE FUNCTION public.moderation_open_reporters(p_type text, p_id uuid) RETURNS uuid[]
    LANGUAGE sql STABLE SECURITY DEFINER
    SET search_path TO 'public'
    AS $$
  SELECT coalesce(array_agg(DISTINCT reporter_id), '{}')
  FROM public.community_reports
  WHERE status = 'open'
    AND ((p_type = 'post' AND post_id = p_id) OR (p_type = 'comment' AND comment_id = p_id))
$$;

--
-- Name: moderation_require(boolean); Type: FUNCTION; Schema: public; Owner: -
--

CREATE FUNCTION public.moderation_require(p_admin boolean) RETURNS uuid
    LANGUAGE plpgsql STABLE SECURITY DEFINER
    SET search_path TO 'public'
    AS $$
DECLARE
  v_uid  uuid := auth.uid();
  v_role text;
BEGIN
  IF v_uid IS NULL THEN
    RAISE EXCEPTION 'not signed in' USING ERRCODE = '42501';
  END IF;
  v_role := public.app_role_of(v_uid);
  IF v_role = 'admin' OR (NOT p_admin AND v_role = 'moderator') THEN
    RETURN v_uid;
  END IF;
  RAISE EXCEPTION 'forbidden: % role required', CASE WHEN p_admin THEN 'admin' ELSE 'moderator' END
    USING ERRCODE = '42501';
END;
$$;

--
-- Name: my_app_role(); Type: FUNCTION; Schema: public; Owner: -
--

CREATE FUNCTION public.my_app_role() RETURNS text
    LANGUAGE plpgsql STABLE SECURITY DEFINER
    SET search_path TO 'public'
    AS $$
BEGIN
  IF auth.uid() IS NULL THEN
    RAISE EXCEPTION 'not signed in' USING ERRCODE = '42501';
  END IF;
  RETURN public.app_role_of(auth.uid());
END;
$$;

--
-- Name: post_ai_credit_movement(uuid, text, bigint, text, text, text, text, text); Type: FUNCTION; Schema: public; Owner: -
--

CREATE FUNCTION public.post_ai_credit_movement(p_user_id uuid, p_movement_type text, p_amount_tokens bigint, p_source text, p_source_ref text, p_reason text, p_actor text, p_idempotency_key text) RETURNS TABLE(status text, movement_id uuid, tokens_remaining bigint)
    LANGUAGE plpgsql SECURITY DEFINER
    SET search_path TO 'public'
    AS $$
DECLARE
  v_prev public.ai_credit_movements%ROWTYPE;
  v_remaining BIGINT;
  v_reserved BIGINT;
  v_after BIGINT;
  v_id UUID;
BEGIN
  IF p_user_id IS NULL OR p_idempotency_key IS NULL
     OR char_length(p_idempotency_key) NOT BETWEEN 16 AND 128
     OR p_movement_type IS NULL
     OR p_movement_type NOT IN ('opening_balance', 'issuance', 'refund', 'revoke', 'expiry', 'adjustment')
     OR p_source IS NULL OR p_source NOT IN ('apple', 'admin', 'system', 'migration')
     OR p_amount_tokens IS NULL OR p_amount_tokens = 0 OR abs(p_amount_tokens) > 1000000000
     OR (p_movement_type IN ('opening_balance', 'issuance', 'refund') AND p_amount_tokens < 0)
     OR (p_movement_type IN ('revoke', 'expiry') AND p_amount_tokens > 0)
     OR (p_movement_type IN ('revoke', 'adjustment') AND (p_reason IS NULL OR char_length(p_reason) NOT BETWEEN 1 AND 200))
     OR (p_reason IS NOT NULL AND char_length(p_reason) NOT BETWEEN 1 AND 200)
     OR (p_source_ref IS NOT NULL AND char_length(p_source_ref) NOT BETWEEN 1 AND 200)
     OR (p_actor IS NOT NULL AND char_length(p_actor) NOT BETWEEN 1 AND 100)
     OR (p_source = 'apple' AND p_source_ref IS NULL)
     OR (p_movement_type = 'opening_balance' AND p_source <> 'migration')
  THEN
    RETURN QUERY SELECT 'invalid'::TEXT, NULL::UUID, NULL::BIGINT;
    RETURN;
  END IF;

  -- Serialise every balance change of this user on the credits row (same lock
  -- reserve / settle / release take), then decide idempotency under it.
  INSERT INTO public.ai_credits (user_id, tokens_remaining, tokens_reserved)
  VALUES (p_user_id, 0, 0)
  ON CONFLICT (user_id) DO NOTHING;
  SELECT c.tokens_remaining, c.tokens_reserved INTO v_remaining, v_reserved
    FROM public.ai_credits c WHERE c.user_id = p_user_id FOR UPDATE;

  SELECT * INTO v_prev FROM public.ai_credit_movements m
   WHERE m.user_id = p_user_id AND m.idempotency_key = p_idempotency_key;
  IF FOUND THEN
    IF v_prev.movement_type = p_movement_type
       AND v_prev.amount_tokens = p_amount_tokens
       AND v_prev.source = p_source
       AND v_prev.source_ref IS NOT DISTINCT FROM p_source_ref THEN
      RETURN QUERY SELECT 'duplicate'::TEXT, v_prev.id, v_remaining;
    ELSE
      RETURN QUERY SELECT 'conflict'::TEXT, v_prev.id, v_remaining;
    END IF;
    RETURN;
  END IF;

  IF p_movement_type = 'opening_balance' THEN
    IF EXISTS (SELECT 1 FROM public.ai_credit_movements m WHERE m.user_id = p_user_id)
       OR p_amount_tokens <> v_remaining + v_reserved - public.ai_credit_expected_total(p_user_id) THEN
      RETURN QUERY SELECT 'opening_mismatch'::TEXT, NULL::UUID, v_remaining;
      RETURN;
    END IF;
    v_after := v_remaining;
  ELSE
    IF v_remaining + p_amount_tokens < 0 THEN
      RETURN QUERY SELECT 'insufficient'::TEXT, NULL::UUID, v_remaining;
      RETURN;
    END IF;
    v_after := v_remaining + p_amount_tokens;
    UPDATE public.ai_credits c
       SET tokens_remaining = v_after, updated_at = now()
     WHERE c.user_id = p_user_id;
  END IF;

  INSERT INTO public.ai_credit_movements (
    user_id, movement_type, amount_tokens, source, source_ref, reason, actor,
    idempotency_key, balance_after
  ) VALUES (
    p_user_id, p_movement_type, p_amount_tokens, p_source, p_source_ref, p_reason, p_actor,
    p_idempotency_key, v_after
  ) RETURNING id INTO v_id;

  RETURN QUERY SELECT 'posted'::TEXT, v_id, v_after;
END;
$$;

--
-- Name: purge_expired_ai_operation_results(integer); Type: FUNCTION; Schema: public; Owner: -
--

CREATE FUNCTION public.purge_expired_ai_operation_results(p_limit integer DEFAULT 1000) RETURNS integer
    LANGUAGE plpgsql SECURITY DEFINER
    SET search_path TO 'public'
    AS $$
DECLARE
  v_n INTEGER;
BEGIN
  DELETE FROM public.ai_operation_results
   WHERE reservation_id IN (
     SELECT reservation_id FROM public.ai_operation_results
      WHERE expires_at <= now()
      ORDER BY expires_at
      LIMIT GREATEST(LEAST(COALESCE(p_limit, 1000), 10000), 1));
  GET DIAGNOSTICS v_n = ROW_COUNT;
  RETURN v_n;
END;
$$;

--
-- Name: reconcile_expired_ai_reservations(integer); Type: FUNCTION; Schema: public; Owner: -
--

CREATE FUNCTION public.reconcile_expired_ai_reservations(p_limit integer DEFAULT 100) RETURNS integer
    LANGUAGE plpgsql SECURITY DEFINER
    SET search_path TO 'public'
    AS $$
DECLARE
  v_count INTEGER;
BEGIN
  WITH expired AS (
    SELECT id, user_id, reserved_tokens
      FROM public.ai_credit_reservations
     WHERE status = 'reserved' AND expires_at <= now()
     ORDER BY expires_at
     LIMIT LEAST(GREATEST(COALESCE(p_limit, 100), 1), 1000)
     FOR UPDATE SKIP LOCKED
  ), updated AS (
    UPDATE public.ai_credit_reservations r
       SET status = 'uncertain', error_code = 'reservation_expired', anomaly = true, updated_at = now()
      FROM expired e WHERE r.id = e.id
    RETURNING r.id, r.user_id, r.reserved_tokens
  )
  INSERT INTO public.ai_credit_ledger (reservation_id, user_id, event_type, amount_tokens, error_code)
  SELECT id, user_id, 'uncertain', reserved_tokens, 'reservation_expired' FROM updated
  ON CONFLICT (reservation_id, event_type) DO NOTHING;
  GET DIAGNOSTICS v_count = ROW_COUNT;
  RETURN v_count;
END;
$$;

--
-- Name: record_ai_provider_attempt_evidence(uuid, uuid, text, text, integer, text, bigint, bigint, bigint, text, text, bigint, text, text); Type: FUNCTION; Schema: public; Owner: -
--

CREATE FUNCTION public.record_ai_provider_attempt_evidence(p_attempt_id uuid, p_user_id uuid, p_dispatch_state text, p_provider_request_id text DEFAULT NULL::text, p_http_status integer DEFAULT NULL::integer, p_error_category text DEFAULT NULL::text, p_prompt_tokens bigint DEFAULT NULL::bigint, p_completion_tokens bigint DEFAULT NULL::bigint, p_total_tokens bigint DEFAULT NULL::bigint, p_usage_state text DEFAULT 'unknown'::text, p_cost_state text DEFAULT 'unknown'::text, p_provider_cost_minor bigint DEFAULT NULL::bigint, p_provider_cost_currency text DEFAULT NULL::text, p_evidence_ref text DEFAULT NULL::text) RETURNS text
    LANGUAGE plpgsql SECURITY DEFINER
    SET search_path TO 'public'
    AS $$
DECLARE
  v_attempt public.ai_credit_provider_attempts%ROWTYPE;
  v_legal BOOLEAN;
BEGIN
  IF p_dispatch_state NOT IN ('accepted', 'completed', 'rejected', 'unknown', 'reconciled')
     OR p_usage_state NOT IN ('unknown', 'reported', 'unavailable', 'conflicting')
     OR p_cost_state NOT IN ('unknown', 'estimated', 'reported', 'billed', 'non_billable_proven')
     OR (p_http_status IS NOT NULL AND p_http_status NOT BETWEEN 100 AND 599)
     OR COALESCE(p_prompt_tokens, 0) < 0
     OR COALESCE(p_completion_tokens, 0) < 0
     OR COALESCE(p_total_tokens, 0) < 0
     OR COALESCE(p_provider_cost_minor, 0) < 0
     OR (p_usage_state = 'reported' AND p_total_tokens IS NULL)
     OR (p_usage_state IN ('unknown', 'unavailable') AND
         (p_prompt_tokens IS NOT NULL OR p_completion_tokens IS NOT NULL OR p_total_tokens IS NOT NULL))
     OR (p_cost_state = 'unknown' AND p_provider_cost_minor IS NOT NULL)
     OR (p_cost_state IN ('estimated', 'reported', 'billed') AND
         (p_provider_cost_minor IS NULL OR p_provider_cost_currency IS NULL)) THEN
    RETURN 'invalid';
  END IF;

  SELECT * INTO v_attempt
    FROM public.ai_credit_provider_attempts
   WHERE id = p_attempt_id AND user_id = p_user_id
   FOR UPDATE;
  IF NOT FOUND THEN RETURN 'not_found'; END IF;

  v_legal := CASE v_attempt.dispatch_state
    WHEN 'created' THEN false
    WHEN 'dispatching' THEN p_dispatch_state IN ('accepted', 'completed', 'rejected', 'unknown')
    WHEN 'accepted' THEN p_dispatch_state IN ('accepted', 'completed', 'rejected', 'unknown')
    WHEN 'unknown' THEN p_dispatch_state IN ('unknown', 'completed', 'rejected', 'reconciled')
    WHEN 'completed' THEN p_dispatch_state IN ('completed', 'reconciled')
    WHEN 'rejected' THEN p_dispatch_state IN ('rejected', 'reconciled')
    WHEN 'reconciled' THEN p_dispatch_state = 'reconciled'
    ELSE false
  END;
  IF NOT v_legal THEN RETURN 'conflict'; END IF;

  IF (v_attempt.provider_request_id IS NOT NULL AND p_provider_request_id IS NOT NULL
        AND v_attempt.provider_request_id <> left(p_provider_request_id, 200))
     OR (v_attempt.http_status IS NOT NULL AND p_http_status IS NOT NULL
        AND v_attempt.http_status <> p_http_status)
     OR (v_attempt.prompt_tokens IS NOT NULL AND p_prompt_tokens IS NOT NULL
        AND v_attempt.prompt_tokens <> p_prompt_tokens)
     OR (v_attempt.completion_tokens IS NOT NULL AND p_completion_tokens IS NOT NULL
        AND v_attempt.completion_tokens <> p_completion_tokens)
     OR (v_attempt.total_tokens IS NOT NULL AND p_total_tokens IS NOT NULL
        AND v_attempt.total_tokens <> p_total_tokens)
     OR (v_attempt.usage_state = 'reported' AND p_usage_state IN ('unavailable', 'conflicting'))
     OR (v_attempt.cost_state <> 'unknown' AND p_cost_state <> 'unknown'
        AND (v_attempt.cost_state <> p_cost_state
             OR v_attempt.provider_cost_minor IS DISTINCT FROM p_provider_cost_minor
             OR v_attempt.provider_cost_currency IS DISTINCT FROM p_provider_cost_currency)) THEN
    UPDATE public.ai_credit_provider_attempts
       SET anomaly = true,
           usage_state = CASE WHEN p_usage_state = 'conflicting' THEN 'conflicting' ELSE usage_state END,
           evidence_ref = COALESCE(evidence_ref, left(p_evidence_ref, 500)),
           updated_at = now()
     WHERE id = p_attempt_id;
    RETURN 'conflict';
  END IF;

  UPDATE public.ai_credit_provider_attempts
     SET dispatch_state = p_dispatch_state,
         provider_request_id = COALESCE(provider_request_id, left(p_provider_request_id, 200)),
         http_status = COALESCE(http_status, p_http_status),
         error_category = COALESCE(left(p_error_category, 100), error_category),
         prompt_tokens = COALESCE(prompt_tokens, p_prompt_tokens),
         completion_tokens = COALESCE(completion_tokens, p_completion_tokens),
         total_tokens = COALESCE(total_tokens, p_total_tokens),
         usage_state = CASE
           WHEN usage_state = 'reported' THEN 'reported'
           WHEN p_usage_state <> 'unknown' THEN p_usage_state
           ELSE usage_state END,
         cost_state = CASE WHEN cost_state <> 'unknown' THEN cost_state ELSE p_cost_state END,
         provider_cost_minor = COALESCE(provider_cost_minor, p_provider_cost_minor),
         provider_cost_currency = COALESCE(provider_cost_currency, p_provider_cost_currency),
         evidence_ref = COALESCE(evidence_ref, left(p_evidence_ref, 500)),
         headers_at = CASE
           WHEN p_dispatch_state IN ('accepted', 'completed') THEN COALESCE(headers_at, now())
           ELSE headers_at END,
         completed_at = CASE
           WHEN p_dispatch_state IN ('completed', 'rejected', 'reconciled')
             THEN COALESCE(completed_at, now())
           ELSE completed_at END,
         updated_at = now()
   WHERE id = p_attempt_id;
  RETURN 'recorded';
END;
$$;

--
-- Name: release_ai_operation(uuid, uuid, text, text); Type: FUNCTION; Schema: public; Owner: -
--

CREATE FUNCTION public.release_ai_operation(p_reservation_id uuid, p_user_id uuid, p_outcome text, p_error_code text DEFAULT NULL::text) RETURNS text
    LANGUAGE plpgsql SECURITY DEFINER
    SET search_path TO 'public'
    AS $$
DECLARE
  v_r public.ai_credit_reservations%ROWTYPE;
BEGIN
  IF p_outcome NOT IN ('known_failed', 'uncertain') THEN RETURN 'invalid_outcome'; END IF;
  SELECT * INTO v_r FROM public.ai_credit_reservations
   WHERE id = p_reservation_id AND user_id = p_user_id FOR UPDATE;
  IF NOT FOUND THEN RETURN 'not_found'; END IF;
  IF v_r.status IN ('settled', 'released') THEN RETURN v_r.status; END IF;

  IF p_outcome = 'uncertain' THEN
    UPDATE public.ai_credit_reservations
       SET status = 'uncertain', error_code = left(p_error_code, 100),
           anomaly = true, updated_at = now()
     WHERE id = v_r.id;
    INSERT INTO public.ai_credit_ledger (reservation_id, user_id, event_type, amount_tokens, error_code)
    VALUES (v_r.id, v_r.user_id, 'uncertain', v_r.reserved_tokens, left(p_error_code, 100))
    ON CONFLICT (reservation_id, event_type) DO NOTHING;
    RETURN 'uncertain';
  END IF;

  IF v_r.reserved_tokens > 0 THEN
    UPDATE public.ai_credits
       SET tokens_reserved = tokens_reserved - v_r.reserved_tokens,
           tokens_remaining = tokens_remaining + v_r.reserved_tokens,
           updated_at = now()
     WHERE user_id = v_r.user_id;
    IF NOT FOUND THEN RAISE EXCEPTION 'ai_credits row missing for reservation %', v_r.id; END IF;
  END IF;

  -- A known provider failure did not consume the call allowance.
  UPDATE public.ai_usage
     SET calls = GREATEST(calls - 1, 0)
   WHERE user_id = v_r.user_id
     AND day = (v_r.created_at AT TIME ZONE 'utc')::date
     AND kind = v_r.kind;

  UPDATE public.ai_credit_reservations
     SET status = 'released', released_at = now(), updated_at = now(),
         error_code = left(p_error_code, 100)
   WHERE id = v_r.id;
  INSERT INTO public.ai_credit_ledger (reservation_id, user_id, event_type, amount_tokens, error_code)
  VALUES (v_r.id, v_r.user_id, 'released', v_r.reserved_tokens, left(p_error_code, 100))
  ON CONFLICT (reservation_id, event_type) DO NOTHING;
  RETURN 'released';
END;
$$;

--
-- Name: reserve_ai_operation(uuid, text, text, text); Type: FUNCTION; Schema: public; Owner: -
--

CREATE FUNCTION public.reserve_ai_operation(p_user_id uuid, p_kind text, p_idempotency_key text, p_payload_fingerprint text) RETURNS TABLE(status text, reservation_id uuid, gate text, reserved_tokens bigint, expires_at timestamp with time zone)
    LANGUAGE plpgsql SECURITY DEFINER
    SET search_path TO 'public'
    AS $_$
DECLARE
  v_tier TEXT;
  v_limit INTEGER;
  v_calls INTEGER;
  v_used INTEGER;
  v_available BIGINT;
  v_reserve BIGINT := 0;
  v_overage BOOLEAN := false;
  v_existing public.ai_credit_reservations%ROWTYPE;
  v_id UUID;
  v_expires TIMESTAMPTZ := now() + interval '15 minutes';
  v_today DATE := (now() AT TIME ZONE 'utc')::date;
  v_week_start DATE := date_trunc('week', (now() AT TIME ZONE 'utc'))::date;
BEGIN
  IF p_user_id IS NULL
     OR p_kind NOT IN ('ai-coach','ai-coach-memory','ai-log-parse','ai-meal-suggest',
                       'ai-smart-nudges','ai-weekly-review','body-check','scan-food')
     OR p_idempotency_key IS NULL
     OR p_idempotency_key !~ '^[A-Za-z0-9._:-]{16,128}$'
     OR p_payload_fingerprint IS NULL
     OR p_payload_fingerprint !~ '^[0-9a-f]{64}$' THEN
    RETURN QUERY SELECT 'denied'::TEXT, NULL::UUID, NULL::TEXT, 0::BIGINT, NULL::TIMESTAMPTZ;
    RETURN;
  END IF;

  -- One account's quota, idempotency, and balance decisions serialize. Row
  -- locks below additionally protect the balance/reservation rows themselves.
  PERFORM pg_advisory_xact_lock(hashtextextended(p_user_id::text, 0));

  -- Opportunistic expiry reconciliation for THIS user, bounded: expired
  -- in-flight reservations become uncertain/anomaly and keep their hold
  -- (never auto-refund — the provider may have billed). Doing it on reserve
  -- means a stranded hold is surfaced by the user's next operation instead
  -- of waiting for an operator job that may not exist; the bound (20,
  -- oldest first) keeps reserve latency predictable, and SKIP LOCKED keeps
  -- it from queueing behind a concurrent settle/release. Runs before the
  -- idempotency lookup so a replayed expired key reports duplicate_uncertain
  -- rather than duplicate_reserved.
  WITH expired AS (
    SELECT r.id
      FROM public.ai_credit_reservations r
     WHERE r.user_id = p_user_id
       AND r.status = 'reserved'
       AND r.expires_at <= now()
     ORDER BY r.expires_at
     LIMIT 20
     FOR UPDATE SKIP LOCKED
  ), updated AS (
    UPDATE public.ai_credit_reservations r
       SET status = 'uncertain', error_code = 'reservation_expired',
           anomaly = true, updated_at = now()
      FROM expired e WHERE r.id = e.id
    RETURNING r.id, r.user_id, r.reserved_tokens
  )
  INSERT INTO public.ai_credit_ledger (reservation_id, user_id, event_type, amount_tokens, error_code)
  SELECT u.id, u.user_id, 'uncertain', u.reserved_tokens, 'reservation_expired' FROM updated u
  ON CONFLICT ON CONSTRAINT ai_credit_ledger_reservation_id_event_type_key DO NOTHING;

  SELECT * INTO v_existing
    FROM public.ai_credit_reservations
   WHERE user_id = p_user_id AND idempotency_key = p_idempotency_key
   FOR UPDATE;
  IF FOUND THEN
    IF v_existing.kind <> p_kind
       OR v_existing.payload_fingerprint IS NULL
       OR v_existing.payload_fingerprint <> p_payload_fingerprint THEN
      -- Key reuse for another operation is evidence, not a new movement:
      -- flag it, but never dispatch, burn quota, or move credits again.
      UPDATE public.ai_credit_reservations
         SET anomaly = true, updated_at = now()
       WHERE id = v_existing.id AND NOT anomaly;
      RETURN QUERY SELECT 'conflict'::TEXT, v_existing.id, v_existing.gate,
                          v_existing.reserved_tokens, v_existing.expires_at;
    ELSE
      RETURN QUERY SELECT ('duplicate_' || v_existing.status)::TEXT, v_existing.id,
                          v_existing.gate, v_existing.reserved_tokens, v_existing.expires_at;
    END IF;
    RETURN;
  END IF;

  -- Canonical entitlement: current_tier() is defined for auth.uid(), so bind
  -- this transaction to the verified user before calling it. The function is
  -- service-role only; a client cannot choose another user here.
  PERFORM set_config('request.jwt.claim.sub', p_user_id::text, true);
  PERFORM set_config('request.jwt.claim.role', 'authenticated', true);
  v_tier := public.current_tier();
  IF v_tier NOT IN ('plus', 'max') THEN v_tier := 'free'; END IF;

  IF p_kind IN ('scan-food', 'body-check') AND v_tier = 'free' THEN
    SELECT COALESCE(SUM(calls), 0) INTO v_used
      FROM public.ai_usage
     WHERE user_id = p_user_id
       AND kind IN ('scan-food', 'body-check')
       AND day >= v_week_start AND day < v_week_start + 7;
    IF v_used >= 3 THEN
      RETURN QUERY SELECT 'denied'::TEXT, NULL::UUID, NULL::TEXT, 0::BIGINT, NULL::TIMESTAMPTZ;
      RETURN;
    END IF;
    v_limit := NULL;
  ELSIF p_kind = 'ai-weekly-review' AND v_tier = 'free' THEN
    RETURN QUERY SELECT 'denied'::TEXT, NULL::UUID, NULL::TEXT, 0::BIGINT, NULL::TIMESTAMPTZ;
    RETURN;
  ELSE
    v_limit := CASE
      WHEN p_kind = 'scan-food' AND v_tier = 'plus' THEN 20
      WHEN p_kind = 'scan-food' AND v_tier = 'max' THEN 40
      WHEN p_kind = 'ai-coach' THEN 60
      WHEN p_kind = 'scan-food' THEN 40
      WHEN p_kind = 'ai-meal-suggest' THEN 30
      WHEN p_kind = 'ai-smart-nudges' THEN 30
      WHEN p_kind = 'ai-weekly-review' THEN 10
      WHEN p_kind = 'ai-coach-memory' THEN 20
      ELSE 20
    END;
  END IF;

  SELECT COALESCE((SELECT calls FROM public.ai_usage
                    WHERE user_id = p_user_id AND day = v_today AND kind = p_kind), 0)
    INTO v_calls;

  IF v_limit IS NOT NULL AND v_calls >= v_limit THEN
    IF p_kind IN ('scan-food', 'body-check', 'ai-weekly-review') THEN
      RETURN QUERY SELECT 'denied'::TEXT, NULL::UUID, NULL::TEXT, 0::BIGINT, NULL::TIMESTAMPTZ;
      RETURN;
    END IF;
    v_overage := true;
    -- Hard maximum authorized charge per operation. Provider output is also
    -- bounded by each handler's max_tokens; input prompts are server-built.
    -- Usage above this cap is recorded as an anomaly and never silently
    -- charged beyond the reservation.
    v_reserve := CASE p_kind
      WHEN 'ai-coach' THEN 32768
      WHEN 'ai-log-parse' THEN 4096
      ELSE 16384
    END;

    INSERT INTO public.ai_credits (user_id, tokens_remaining, tokens_reserved)
    VALUES (p_user_id, 0, 0)
    ON CONFLICT (user_id) DO NOTHING;
    SELECT tokens_remaining INTO v_available
      FROM public.ai_credits WHERE user_id = p_user_id FOR UPDATE;
    IF COALESCE(v_available, 0) < v_reserve THEN
      RETURN QUERY SELECT 'denied'::TEXT, NULL::UUID, NULL::TEXT, 0::BIGINT, NULL::TIMESTAMPTZ;
      RETURN;
    END IF;
    UPDATE public.ai_credits
       SET tokens_remaining = tokens_remaining - v_reserve,
           tokens_reserved = tokens_reserved + v_reserve,
           updated_at = now()
     WHERE user_id = p_user_id;
  END IF;

  INSERT INTO public.ai_usage (user_id, day, kind, calls)
  VALUES (p_user_id, v_today, p_kind, 1)
  ON CONFLICT (user_id, day, kind)
  DO UPDATE SET calls = public.ai_usage.calls + 1;

  INSERT INTO public.ai_credit_reservations (
    user_id, idempotency_key, payload_fingerprint, kind, gate, reserved_tokens, expires_at
  ) VALUES (
    p_user_id, p_idempotency_key, p_payload_fingerprint, p_kind,
    CASE WHEN v_overage THEN 'overage' ELSE 'ok' END,
    v_reserve, v_expires
  ) RETURNING id INTO v_id;

  INSERT INTO public.ai_credit_ledger (reservation_id, user_id, event_type, amount_tokens)
  VALUES (v_id, p_user_id, 'reserved', v_reserve);

  RETURN QUERY SELECT 'reserved'::TEXT, v_id,
                      CASE WHEN v_overage THEN 'overage' ELSE 'ok' END,
                      v_reserve, v_expires;
END;
$_$;

--
-- Name: reward_amount_for(text); Type: FUNCTION; Schema: public; Owner: -
--

CREATE FUNCTION public.reward_amount_for(p_ref_key text) RETURNS integer
    LANGUAGE plpgsql STABLE SECURITY DEFINER
    SET search_path TO 'public'
    AS $_$
DECLARE
  v_parts TEXT[];
  v_date DATE;
  v_key TEXT;
  v_today DATE := (now() AT TIME ZONE 'UTC')::date;
  -- `WeeklyChallenges.pool`, đúng thứ tự (thứ tự quyết định xoay vòng)
  v_pool TEXT[] := ARRAY['workouts_5','workouts_3','protein_7','steps_50k','sleep_7','log_7','calories_5','water_7'];
  v_tiers TEXT[] := ARRAY['silver','bronze','gold','silver','silver','gold','silver','silver'];
  v_n INTEGER;
  v_i INTEGER;
  v_tier TEXT;
BEGIN
  IF p_ref_key IS NULL OR p_ref_key = '' THEN RETURN NULL; END IF;

  IF p_ref_key = 'welcome' THEN
    RETURN (SELECT coins FROM public.reward_prices WHERE reward_key = 'welcome');
  END IF;

  IF p_ref_key LIKE 'd:%' THEN
    v_parts := string_to_array(p_ref_key, ':');
    IF array_length(v_parts, 1) <> 3 THEN RETURN NULL; END IF;
    IF v_parts[2] !~ '^\d{4}-\d{2}-\d{2}$' THEN RETURN NULL; END IF;
    BEGIN
      v_date := v_parts[2]::date;
    EXCEPTION WHEN others THEN
      RETURN NULL;
    END;
    IF v_date > v_today + 1 THEN RETURN NULL; END IF;
    IF v_date < v_today - 2 THEN RETURN NULL; END IF;
    IF v_parts[3] = 'streak' THEN
      RETURN (SELECT coins FROM public.reward_prices WHERE reward_key = 'streak:max');
    END IF;
    RETURN (SELECT coins FROM public.reward_prices WHERE reward_key = 'quest:' || v_parts[3]);
  END IF;

  IF p_ref_key LIKE 'ch:%' THEN
    v_parts := string_to_array(p_ref_key, ':');
    IF array_length(v_parts, 1) <> 4 THEN RETURN NULL; END IF;
    IF v_parts[3] !~ '^\d{4}-\d{2}-\d{2}$' THEN RETURN NULL; END IF;
    BEGIN
      v_date := v_parts[3]::date;
    EXCEPTION WHEN others THEN
      RETURN NULL;
    END;
    IF extract(isodow FROM v_date) <> 1 THEN RETURN NULL; END IF;
    IF v_date > v_today + 1 OR v_date < v_today - 15 THEN RETURN NULL; END IF;
    v_key := v_parts[4];
    IF v_key = 'koa_week' THEN
      v_tier := 'silver';
    ELSE
      v_n := (to_char(v_date, 'YYYYMMDD')::bigint % 8)::int;
      v_tier := NULL;
      FOR v_i IN 0..2 LOOP
        IF v_pool[((v_n + v_i) % 8) + 1] = v_key THEN
          v_tier := v_tiers[((v_n + v_i) % 8) + 1];
        END IF;
      END LOOP;
      IF v_tier IS NULL THEN RETURN NULL; END IF;
    END IF;
    IF v_parts[2] <> v_tier THEN RETURN NULL; END IF;
    RETURN (SELECT coins FROM public.reward_prices WHERE reward_key = 'challenge:' || v_tier);
  END IF;

  -- `w:` (thưởng tuần kiểu RN) đã bỏ: đuôi tự do = nhận lại vô hạn. Rơi xuống NULL.

  IF p_ref_key LIKE 'set:%' THEN
    RETURN (SELECT coins FROM public.reward_prices WHERE reward_key = p_ref_key);
  END IF;

  -- khám phá app, một lần: `x:<việc>` (không thêm dấu `:` nào nữa)
  IF p_ref_key LIKE 'x:%' THEN
    v_key := substring(p_ref_key from 3);
    IF v_key = '' OR position(':' in v_key) > 0 THEN RETURN NULL; END IF;
    RETURN (SELECT coins FROM public.reward_prices WHERE reward_key = 'explore:' || v_key);
  END IF;

  RETURN NULL;
END;
$_$;

--
-- Name: set_mascot_worn(text, text[]); Type: FUNCTION; Schema: public; Owner: -
--

CREATE FUNCTION public.set_mascot_worn(p_on text, p_off text[] DEFAULT '{}'::text[]) RETURNS boolean
    LANGUAGE plpgsql SECURITY DEFINER
    SET search_path TO 'public'
    AS $$
DECLARE
  v_uid UUID := auth.uid();
  v_found BOOLEAN := true;
BEGIN
  IF v_uid IS NULL THEN
    RAISE EXCEPTION 'not signed in';
  END IF;
  PERFORM pg_advisory_xact_lock(hashtextextended(v_uid::text, 0));
  IF p_on IS NOT NULL THEN
    UPDATE public.mascot_inventory SET equipped = true WHERE user_id = v_uid AND item_key = p_on;
    v_found := FOUND;
  END IF;
  UPDATE public.mascot_inventory
     SET equipped = false
   WHERE user_id = v_uid
     AND item_key = ANY(COALESCE(p_off, '{}'))
     AND item_key IS DISTINCT FROM p_on;
  RETURN v_found;
END;
$$;

--
-- Name: settle_ai_operation(uuid, uuid, bigint, text); Type: FUNCTION; Schema: public; Owner: -
--

CREATE FUNCTION public.settle_ai_operation(p_reservation_id uuid, p_user_id uuid, p_actual_tokens bigint, p_provider_ref text DEFAULT NULL::text) RETURNS text
    LANGUAGE plpgsql SECURITY DEFINER
    SET search_path TO 'public'
    AS $$
DECLARE
  v_r public.ai_credit_reservations%ROWTYPE;
  v_charge BIGINT;
BEGIN
  SELECT * INTO v_r FROM public.ai_credit_reservations
   WHERE id = p_reservation_id AND user_id = p_user_id FOR UPDATE;
  IF NOT FOUND THEN RETURN 'not_found'; END IF;
  IF v_r.status = 'settled' THEN RETURN 'settled'; END IF;
  IF v_r.status = 'released' THEN RETURN 'released'; END IF;

  IF p_actual_tokens IS NULL OR p_actual_tokens < 0 OR p_actual_tokens > 10000000 THEN
    UPDATE public.ai_credit_reservations
       SET status = 'uncertain', error_code = 'invalid_usage', anomaly = true, updated_at = now()
     WHERE id = v_r.id;
    INSERT INTO public.ai_credit_ledger (reservation_id, user_id, event_type, amount_tokens, error_code)
    VALUES (v_r.id, v_r.user_id, 'uncertain', v_r.reserved_tokens, 'invalid_usage')
    ON CONFLICT (reservation_id, event_type) DO NOTHING;
    RETURN 'uncertain';
  END IF;

  v_charge := CASE WHEN v_r.gate = 'overage'
                   THEN LEAST(p_actual_tokens, v_r.reserved_tokens) ELSE 0 END;

  IF v_r.reserved_tokens > 0 THEN
    UPDATE public.ai_credits
       SET tokens_reserved = tokens_reserved - v_r.reserved_tokens,
           tokens_remaining = tokens_remaining + (v_r.reserved_tokens - v_charge),
           updated_at = now()
     WHERE user_id = v_r.user_id;
    IF NOT FOUND THEN RAISE EXCEPTION 'ai_credits row missing for reservation %', v_r.id; END IF;
  END IF;

  INSERT INTO public.ai_usage (user_id, day, kind, calls, tokens, overage_tokens)
  VALUES (v_r.user_id, (v_r.created_at AT TIME ZONE 'utc')::date, v_r.kind, 0,
          p_actual_tokens, v_charge)
  ON CONFLICT (user_id, day, kind)
  DO UPDATE SET tokens = public.ai_usage.tokens + EXCLUDED.tokens,
                overage_tokens = public.ai_usage.overage_tokens + EXCLUDED.overage_tokens;

  UPDATE public.ai_credit_reservations
     SET status = 'settled', settled_tokens = p_actual_tokens,
         charged_tokens = v_charge, settled_at = now(), updated_at = now(),
         provider_ref = left(p_provider_ref, 200),
         anomaly = p_actual_tokens > v_r.reserved_tokens AND v_r.gate = 'overage',
         error_code = CASE WHEN p_actual_tokens > v_r.reserved_tokens AND v_r.gate = 'overage'
                           THEN 'usage_exceeds_reservation' ELSE NULL END
   WHERE id = v_r.id;

  INSERT INTO public.ai_credit_ledger (reservation_id, user_id, event_type, amount_tokens, error_code)
  VALUES (v_r.id, v_r.user_id, 'settled', v_charge,
          CASE WHEN p_actual_tokens > v_r.reserved_tokens AND v_r.gate = 'overage'
               THEN 'usage_exceeds_reservation' ELSE NULL END)
  ON CONFLICT (reservation_id, event_type) DO NOTHING;
  RETURN 'settled';
END;
$$;

--
-- Name: share_progress(integer, boolean, boolean, uuid, text, text); Type: FUNCTION; Schema: public; Owner: -
--

CREATE FUNCTION public.share_progress(p_weeks integer, p_weight boolean DEFAULT true, p_waist boolean DEFAULT false, p_lift_exercise_id uuid DEFAULT NULL::uuid, p_caption text DEFAULT ''::text, p_visibility text DEFAULT 'public'::text) RETURNS uuid
    LANGUAGE plpgsql SECURITY DEFINER
    SET search_path TO 'public'
    AS $$
DECLARE
  v_uid uuid := auth.uid();
  v_id  uuid;
BEGIN
  IF v_uid IS NULL THEN
    RAISE EXCEPTION 'not signed in' USING ERRCODE = '42501';
  END IF;
  IF NOT EXISTS (SELECT 1 FROM public.community_profiles WHERE user_id = v_uid) THEN
    RAISE EXCEPTION 'community profile required' USING ERRCODE = 'P0001';
  END IF;
  IF p_visibility NOT IN ('public', 'followers') THEN
    RAISE EXCEPTION 'bad visibility' USING ERRCODE = '22023';
  END IF;

  INSERT INTO public.community_posts (author_id, kind, source_id, payload, caption, visibility)
  VALUES (
    v_uid,
    'progress',
    NULL,
    public.build_progress_payload(p_weeks, p_weight, p_waist, p_lift_exercise_id),
    left(coalesce(btrim(p_caption), ''), 500),
    p_visibility
  )
  RETURNING id INTO v_id;
  RETURN v_id;
END;
$$;

--
-- Name: share_progress_with_art(integer, boolean, boolean, uuid, text, text, uuid); Type: FUNCTION; Schema: public; Owner: -
--

CREATE FUNCTION public.share_progress_with_art(p_weeks integer, p_weight boolean, p_waist boolean, p_lift_exercise_id uuid, p_caption text, p_visibility text, p_art_id uuid) RETURNS uuid
    LANGUAGE plpgsql SECURITY DEFINER
    SET search_path TO 'public'
    AS $$
DECLARE
  v_id uuid;
BEGIN
  PERFORM public.community_art_usable(p_art_id, 'progress');
  v_id := public.share_progress(p_weeks, p_weight, p_waist, p_lift_exercise_id, p_caption, p_visibility);
  UPDATE public.community_posts SET art_id = p_art_id WHERE id = v_id;
  RETURN v_id;
END;
$$;

--
-- Name: share_recipe(uuid, text, text, text); Type: FUNCTION; Schema: public; Owner: -
--

CREATE FUNCTION public.share_recipe(p_entry_id uuid, p_title text, p_caption text DEFAULT ''::text, p_visibility text DEFAULT 'public'::text) RETURNS uuid
    LANGUAGE plpgsql SECURITY DEFINER
    SET search_path TO 'public'
    AS $$
DECLARE
  v_uid         uuid := auth.uid();
  v_title       text := btrim(coalesce(p_title, ''));
  v_meal_type   text;
  v_ingredients jsonb;
  v_n           integer;
  v_id          uuid;
BEGIN
  IF v_uid IS NULL THEN
    RAISE EXCEPTION 'not signed in' USING ERRCODE = '42501';
  END IF;
  IF NOT EXISTS (SELECT 1 FROM public.community_profiles WHERE user_id = v_uid) THEN
    RAISE EXCEPTION 'community profile required' USING ERRCODE = 'P0001';
  END IF;
  IF p_visibility NOT IN ('public', 'followers') THEN
    RAISE EXCEPTION 'bad visibility' USING ERRCODE = '22023';
  END IF;
  -- Tên món là CHỮ của người đăng — `meal_entries` không có cột tên, chỉ có
  -- `meal_type`. Bắt buộc, vì một thẻ Recipe không tên là "Bữa trưa" của một
  -- người lạ, không phải một công thức.
  IF char_length(v_title) < 1 OR char_length(v_title) > 80 THEN
    RAISE EXCEPTION 'bad title' USING ERRCODE = '22023';
  END IF;

  -- Bữa của CHÍNH người gọi. Bữa của người khác trả về đúng câu "không thấy"
  -- như bữa không tồn tại: không để lộ rằng ID ấy có thật.
  SELECT e.meal_type INTO v_meal_type
  FROM public.meal_entries e
  WHERE e.id = p_entry_id AND e.user_id = v_uid;
  IF NOT FOUND THEN
    RAISE EXCEPTION 'meal not found' USING ERRCODE = 'P0002';
  END IF;
  IF EXISTS (SELECT 1 FROM public.community_posts WHERE author_id = v_uid AND source_id = p_entry_id) THEN
    RAISE EXCEPTION 'already shared' USING ERRCODE = '23505';
  END IF;

  -- Nguyên liệu theo thứ tự ghi. Tối đa 50 dòng: một bữa thật không có nhiều
  -- hơn, và một payload không giới hạn là một bài có thể làm nặng feed của
  -- người khác.
  SELECT
    coalesce(jsonb_agg(jsonb_build_object(
      'name',      coalesce(nullif(btrim(it.food_name), ''), '?'),
      'grams',     CASE WHEN f.id IS NOT NULL AND f.serving_g > 0 AND it.servings > 0
                        THEN round(it.servings * f.serving_g) END,
      'kcal',      round(coalesce(it.kcal, 0)),
      'protein',   round(coalesce(it.protein_g, 0)),
      'carbs',     round(coalesce(it.carbs_g, 0)),
      'fat',       round(coalesce(it.fat_g, 0))
    ) ORDER BY it.created_at, it.id), '[]'::jsonb),
    count(*)
    INTO v_ingredients, v_n
  FROM (
    SELECT * FROM public.meal_entry_items
    WHERE meal_entry_id = p_entry_id
    ORDER BY created_at, id
    LIMIT 50
  ) it
  LEFT JOIN public.food_items f ON f.id = it.food_item_id;

  IF v_n = 0 THEN
    RAISE EXCEPTION 'empty meal' USING ERRCODE = '22023';
  END IF;

  INSERT INTO public.community_posts (author_id, kind, source_id, payload, caption, visibility)
  VALUES (
    v_uid,
    'recipe',
    p_entry_id,
    jsonb_build_object(
      'title',           v_title,
      'mealType',        v_meal_type,
      -- TỔNG CÁC DÒNG, cộng từ chính các số đã làm tròn ở trên — xem khối đầu tệp.
      'kcal',            (SELECT coalesce(sum((x->>'kcal')::numeric), 0) FROM jsonb_array_elements(v_ingredients) x),
      'protein',         (SELECT coalesce(sum((x->>'protein')::numeric), 0) FROM jsonb_array_elements(v_ingredients) x),
      'carbs',           (SELECT coalesce(sum((x->>'carbs')::numeric), 0) FROM jsonb_array_elements(v_ingredients) x),
      'fat',             (SELECT coalesce(sum((x->>'fat')::numeric), 0) FROM jsonb_array_elements(v_ingredients) x),
      'ingredientCount', v_n,
      'ingredients',     v_ingredients
    ),
    left(coalesce(btrim(p_caption), ''), 500),
    p_visibility
  )
  RETURNING id INTO v_id;

  RETURN v_id;
END;
$$;

--
-- Name: share_recipe_with_art(uuid, text, text, text, uuid); Type: FUNCTION; Schema: public; Owner: -
--

CREATE FUNCTION public.share_recipe_with_art(p_entry_id uuid, p_title text, p_caption text, p_visibility text, p_art_id uuid) RETURNS uuid
    LANGUAGE plpgsql SECURITY DEFINER
    SET search_path TO 'public'
    AS $$
DECLARE
  v_id uuid;
BEGIN
  PERFORM public.community_art_usable(p_art_id, 'recipe');
  v_id := public.share_recipe(p_entry_id, p_title, p_caption, p_visibility);
  UPDATE public.community_posts SET art_id = p_art_id WHERE id = v_id;
  RETURN v_id;
END;
$$;

--
-- Name: share_workout(uuid, text, text, integer); Type: FUNCTION; Schema: public; Owner: -
--

CREATE FUNCTION public.share_workout(p_session_id uuid, p_caption text DEFAULT ''::text, p_visibility text DEFAULT 'public'::text, p_minutes integer DEFAULT NULL::integer) RETURNS uuid
    LANGUAGE plpgsql SECURITY DEFINER
    SET search_path TO 'public'
    AS $$
DECLARE
  v_uid       uuid := auth.uid();
  s           public.workout_sessions%ROWTYPE;
  v_exercises jsonb;
  v_id        uuid;
BEGIN
  IF v_uid IS NULL THEN
    RAISE EXCEPTION 'not signed in' USING ERRCODE = '42501';
  END IF;
  IF NOT EXISTS (SELECT 1 FROM public.community_profiles WHERE user_id = v_uid) THEN
    RAISE EXCEPTION 'community profile required' USING ERRCODE = 'P0001';
  END IF;
  IF p_visibility NOT IN ('public', 'followers') THEN
    RAISE EXCEPTION 'bad visibility' USING ERRCODE = '22023';
  END IF;

  SELECT * INTO s FROM public.workout_sessions WHERE id = p_session_id AND user_id = v_uid;
  IF NOT FOUND THEN
    RAISE EXCEPTION 'session not found' USING ERRCODE = 'P0002';
  END IF;
  IF EXISTS (SELECT 1 FROM public.community_posts WHERE author_id = v_uid AND source_id = p_session_id) THEN
    RAISE EXCEPTION 'already shared' USING ERRCODE = '23505';
  END IF;

  WITH raw AS (
    SELECT
      nullif(e->>'exerciseId', '')                         AS eid,
      coalesce(nullif(btrim(e->>'exerciseName'), ''), '?') AS ename,
      coalesce((e->>'weight')::numeric, 0)                 AS w,
      coalesce(round((e->>'reps')::numeric)::int, 0)       AS r,
      ord
    FROM jsonb_array_elements(coalesce(s.sets, '[]'::jsonb)) WITH ORDINALITY AS t(e, ord)
    WHERE coalesce((e->>'warmup')::boolean, false) = false
  ),
  per AS (
    SELECT
      coalesce(eid, 'name:' || ename)                   AS k,
      min(eid)                                          AS eid,
      min(ename)                                        AS ename,
      min(ord)                                          AS first_ord,
      count(*)                                          AS n_sets,
      (array_agg(w ORDER BY w DESC, r DESC))[1]         AS top_w,
      (array_agg(r ORDER BY w DESC, r DESC))[1]         AS top_r
    FROM raw
    GROUP BY 1
  )
  SELECT coalesce(jsonb_agg(
           jsonb_build_object(
             'exerciseId',   per.eid,
             'exerciseName', per.ename,
             'library',      coalesce(x.user_id IS NULL AND x.id IS NOT NULL, false),
             'sets',         per.n_sets,
             'weight',       per.top_w,
             'reps',         per.top_r
           ) ORDER BY per.first_ord), '[]'::jsonb)
    INTO v_exercises
  FROM per
  LEFT JOIN public.exercises x ON x.id::text = per.eid;

  IF jsonb_array_length(v_exercises) = 0 THEN
    RAISE EXCEPTION 'empty session' USING ERRCODE = '22023';
  END IF;

  INSERT INTO public.community_posts (author_id, kind, source_id, payload, caption, visibility)
  VALUES (
    v_uid,
    'workout',
    p_session_id,
    jsonb_build_object(
      'title',         nullif(btrim(s.template_name), ''),
      'performedAt',   s.date_time,
      'volumeKg',      round(coalesce(s.volume_load, 0)::numeric, 1),
      'pr',            coalesce(s.pr_detected, false),
      'minutes',       CASE WHEN p_minutes BETWEEN 1 AND 600 THEN p_minutes END,
      'exerciseCount', jsonb_array_length(v_exercises),
      'exercises',     v_exercises
    ),
    left(coalesce(btrim(p_caption), ''), 500),
    p_visibility
  )
  RETURNING id INTO v_id;

  RETURN v_id;
END;
$$;

--
-- Name: share_workout_with_art(uuid, text, text, integer, uuid); Type: FUNCTION; Schema: public; Owner: -
--

CREATE FUNCTION public.share_workout_with_art(p_session_id uuid, p_caption text, p_visibility text, p_minutes integer, p_art_id uuid) RETURNS uuid
    LANGUAGE plpgsql SECURITY DEFINER
    SET search_path TO 'public'
    AS $$
DECLARE
  v_id uuid;
BEGIN
  PERFORM public.community_art_usable(p_art_id, 'workout');
  v_id := public.share_workout(p_session_id, p_caption, p_visibility, p_minutes);
  UPDATE public.community_posts SET art_id = p_art_id WHERE id = v_id;
  RETURN v_id;
END;
$$;

--
-- Name: spend_ai_tokens(text, bigint, boolean); Type: FUNCTION; Schema: public; Owner: -
--

CREATE FUNCTION public.spend_ai_tokens(p_kind text, p_tokens bigint, p_overage boolean) RETURNS void
    LANGUAGE plpgsql SECURITY DEFINER
    SET search_path TO 'public'
    AS $$
BEGIN
  RAISE EXCEPTION 'spend_ai_tokens deprecated: settle an ai_credit_reservation';
END;
$$;

--
-- Name: store_ai_operation_result(uuid, uuid, bytea, text, text); Type: FUNCTION; Schema: public; Owner: -
--

CREATE FUNCTION public.store_ai_operation_result(p_reservation_id uuid, p_user_id uuid, p_body_ciphertext bytea, p_body_sha256 text, p_key_id text) RETURNS text
    LANGUAGE plpgsql SECURITY DEFINER
    SET search_path TO 'public'
    AS $_$
DECLARE
  v_r public.ai_credit_reservations%ROWTYPE;
BEGIN
  IF p_reservation_id IS NULL OR p_user_id IS NULL
     OR p_body_ciphertext IS NULL OR octet_length(p_body_ciphertext) NOT BETWEEN 29 AND 98304
     OR p_body_sha256 IS NULL OR p_body_sha256 !~ '^[0-9a-f]{64}$'
     OR p_key_id IS NULL OR p_key_id !~ '^[A-Za-z0-9._-]{1,32}$' THEN
    RETURN 'invalid';
  END IF;
  SELECT * INTO v_r FROM public.ai_credit_reservations
   WHERE id = p_reservation_id AND user_id = p_user_id FOR UPDATE;
  IF NOT FOUND THEN RETURN 'not_found'; END IF;
  IF v_r.kind NOT IN ('scan-food', 'ai-meal-suggest', 'ai-weekly-review', 'body-check',
                      'ai-log-parse', 'ai-smart-nudges', 'ai-coach-memory') THEN
    RETURN 'excluded_kind';
  END IF;
  IF v_r.status NOT IN ('settled', 'uncertain') THEN RETURN 'not_answered'; END IF;
  INSERT INTO public.ai_operation_results (
    reservation_id, user_id, kind, body_ciphertext, body_sha256, key_id
  ) VALUES (
    v_r.id, v_r.user_id, v_r.kind, p_body_ciphertext, p_body_sha256, p_key_id
  ) ON CONFLICT (reservation_id) DO NOTHING;
  IF NOT FOUND THEN RETURN 'exists'; END IF;
  RETURN 'stored';
END;
$_$;

--
-- Name: trim_coach_memory(); Type: FUNCTION; Schema: public; Owner: -
--

CREATE FUNCTION public.trim_coach_memory() RETURNS trigger
    LANGUAGE plpgsql SECURITY DEFINER
    SET search_path TO 'public'
    AS $$
DECLARE
  MAX_FACTS CONSTANT INTEGER := 40;
BEGIN
  DELETE FROM public.coach_memory
   WHERE id IN (
     SELECT id FROM public.coach_memory
      WHERE user_id = NEW.user_id
      ORDER BY last_confirmed DESC
      OFFSET MAX_FACTS
   );
  RETURN NULL;
END;
$$;

--
-- Name: update_updated_at_column(); Type: FUNCTION; Schema: public; Owner: -
--

CREATE FUNCTION public.update_updated_at_column() RETURNS trigger
    LANGUAGE plpgsql
    SET search_path TO 'public'
    AS $$
BEGIN
  NEW.updated_at = now();
  RETURN NEW;
END;
$$;

--
-- Name: use_streak_freeze(date); Type: FUNCTION; Schema: public; Owner: -
--

CREATE FUNCTION public.use_streak_freeze(p_date date) RETURNS boolean
    LANGUAGE plpgsql SECURITY DEFINER
    SET search_path TO 'public'
    AS $$
DECLARE
  v_uid UUID := auth.uid();
  v_id UUID;
BEGIN
  IF v_uid IS NULL THEN
    RAISE EXCEPTION 'not signed in';
  END IF;

  IF p_date > CURRENT_DATE + 1 OR p_date < CURRENT_DATE - 3 THEN
    RAISE EXCEPTION 'freeze window';
  END IF;

  IF EXISTS (
    SELECT 1 FROM public.streak_freezes WHERE user_id = v_uid AND used_on = p_date
  ) THEN
    RETURN false;
  END IF;

  SELECT id INTO v_id
    FROM public.streak_freezes
    WHERE user_id = v_uid AND used_on IS NULL
    ORDER BY acquired_at
    LIMIT 1
    FOR UPDATE SKIP LOCKED;

  IF v_id IS NULL THEN
    RETURN false;
  END IF;

  BEGIN
    UPDATE public.streak_freezes SET used_on = p_date WHERE id = v_id;
  EXCEPTION WHEN unique_violation THEN
    /* Another caller covered this day between the check above and this write.
       That is the same answer the check gives, so it is the same return value:
       the day is covered, this call did not do it, and no freeze was spent. */
    RETURN false;
  END;

  RETURN true;
END;
$$;

--
-- Name: ai_admin_refunds; Type: TABLE; Schema: public; Owner: -
--

CREATE TABLE public.ai_admin_refunds (
    reservation_id uuid NOT NULL,
    user_id uuid NOT NULL,
    actor_id uuid,
    reason text NOT NULL,
    calls_refunded integer NOT NULL,
    tokens_refunded bigint DEFAULT 0 NOT NULL,
    movement_id uuid,
    created_at timestamp with time zone DEFAULT now() NOT NULL,
    CONSTRAINT ai_admin_refunds_calls_refunded_check CHECK ((calls_refunded = ANY (ARRAY[0, 1]))),
    CONSTRAINT ai_admin_refunds_reason_check CHECK (((char_length(reason) >= 3) AND (char_length(reason) <= 200))),
    CONSTRAINT ai_admin_refunds_tokens_refunded_check CHECK ((tokens_refunded >= 0))
);

ALTER TABLE ONLY public.ai_admin_refunds FORCE ROW LEVEL SECURITY;

--
-- Name: ai_admin_usage_resets; Type: TABLE; Schema: public; Owner: -
--

CREATE TABLE public.ai_admin_usage_resets (
    id uuid DEFAULT gen_random_uuid() NOT NULL,
    batch_id uuid NOT NULL,
    user_id uuid NOT NULL,
    actor_id uuid,
    day date NOT NULL,
    kind text NOT NULL,
    calls_before integer NOT NULL,
    reason text NOT NULL,
    created_at timestamp with time zone DEFAULT now() NOT NULL,
    CONSTRAINT ai_admin_usage_resets_calls_before_check CHECK ((calls_before > 0)),
    CONSTRAINT ai_admin_usage_resets_reason_check CHECK (((char_length(reason) >= 3) AND (char_length(reason) <= 200)))
);

ALTER TABLE ONLY public.ai_admin_usage_resets FORCE ROW LEVEL SECURITY;

--
-- Name: ai_conversations; Type: TABLE; Schema: public; Owner: -
--

CREATE TABLE public.ai_conversations (
    id uuid DEFAULT gen_random_uuid() NOT NULL,
    user_id uuid NOT NULL,
    title text DEFAULT 'Cuộc trò chuyện mới'::text NOT NULL,
    created_at timestamp with time zone DEFAULT now() NOT NULL,
    updated_at timestamp with time zone DEFAULT now() NOT NULL
);

--
-- Name: ai_credit_reservations; Type: TABLE; Schema: public; Owner: -
--

CREATE TABLE public.ai_credit_reservations (
    id uuid DEFAULT gen_random_uuid() NOT NULL,
    user_id uuid NOT NULL,
    idempotency_key text NOT NULL,
    kind text NOT NULL,
    gate text NOT NULL,
    reserved_tokens bigint NOT NULL,
    settled_tokens bigint,
    charged_tokens bigint,
    status text DEFAULT 'reserved'::text NOT NULL,
    provider_ref text,
    error_code text,
    anomaly boolean DEFAULT false NOT NULL,
    created_at timestamp with time zone DEFAULT now() NOT NULL,
    expires_at timestamp with time zone DEFAULT (now() + '00:15:00'::interval) NOT NULL,
    settled_at timestamp with time zone,
    released_at timestamp with time zone,
    updated_at timestamp with time zone DEFAULT now() NOT NULL,
    payload_fingerprint text,
    CONSTRAINT ai_credit_reservations_charged_tokens_check CHECK (((charged_tokens IS NULL) OR (charged_tokens >= 0))),
    CONSTRAINT ai_credit_reservations_check CHECK (((gate = 'overage'::text) = (reserved_tokens > 0))),
    CONSTRAINT ai_credit_reservations_check1 CHECK (((status <> 'settled'::text) OR ((settled_tokens IS NOT NULL) AND (charged_tokens IS NOT NULL) AND (settled_at IS NOT NULL)))),
    CONSTRAINT ai_credit_reservations_check2 CHECK (((status <> 'released'::text) OR (released_at IS NOT NULL))),
    CONSTRAINT ai_credit_reservations_error_code_check CHECK (((error_code IS NULL) OR (char_length(error_code) <= 100))),
    CONSTRAINT ai_credit_reservations_gate_check CHECK ((gate = ANY (ARRAY['ok'::text, 'overage'::text]))),
    CONSTRAINT ai_credit_reservations_idempotency_key_check CHECK (((char_length(idempotency_key) >= 16) AND (char_length(idempotency_key) <= 128))),
    CONSTRAINT ai_credit_reservations_kind_check CHECK ((kind = ANY (ARRAY['ai-coach'::text, 'ai-coach-memory'::text, 'ai-log-parse'::text, 'ai-meal-suggest'::text, 'ai-smart-nudges'::text, 'ai-weekly-review'::text, 'body-check'::text, 'scan-food'::text]))),
    CONSTRAINT ai_credit_reservations_payload_fingerprint_check CHECK (((payload_fingerprint IS NULL) OR (payload_fingerprint ~ '^[0-9a-f]{64}$'::text))),
    CONSTRAINT ai_credit_reservations_provider_ref_check CHECK (((provider_ref IS NULL) OR (char_length(provider_ref) <= 200))),
    CONSTRAINT ai_credit_reservations_reserved_tokens_check CHECK ((reserved_tokens >= 0)),
    CONSTRAINT ai_credit_reservations_settled_tokens_check CHECK (((settled_tokens IS NULL) OR (settled_tokens >= 0))),
    CONSTRAINT ai_credit_reservations_status_check CHECK ((status = ANY (ARRAY['reserved'::text, 'settled'::text, 'released'::text, 'uncertain'::text])))
);

ALTER TABLE ONLY public.ai_credit_reservations FORCE ROW LEVEL SECURITY;

--
-- Name: ai_credit_anomalies; Type: VIEW; Schema: public; Owner: -
--

CREATE VIEW public.ai_credit_anomalies WITH (security_invoker='true') AS
 SELECT id,
    user_id,
    kind,
    gate,
    reserved_tokens,
    settled_tokens,
    charged_tokens,
    status,
    error_code,
    anomaly,
    created_at,
    expires_at,
    updated_at
   FROM public.ai_credit_reservations
  WHERE (anomaly OR (status = 'uncertain'::text));

--
-- Name: ai_credit_ledger; Type: TABLE; Schema: public; Owner: -
--

CREATE TABLE public.ai_credit_ledger (
    id uuid DEFAULT gen_random_uuid() NOT NULL,
    reservation_id uuid NOT NULL,
    user_id uuid NOT NULL,
    event_type text NOT NULL,
    amount_tokens bigint NOT NULL,
    error_code text,
    created_at timestamp with time zone DEFAULT now() NOT NULL,
    CONSTRAINT ai_credit_ledger_amount_tokens_check CHECK ((amount_tokens >= 0)),
    CONSTRAINT ai_credit_ledger_error_code_check CHECK (((error_code IS NULL) OR (char_length(error_code) <= 100))),
    CONSTRAINT ai_credit_ledger_event_type_check CHECK ((event_type = ANY (ARRAY['reserved'::text, 'settled'::text, 'released'::text, 'uncertain'::text])))
);

ALTER TABLE ONLY public.ai_credit_ledger FORCE ROW LEVEL SECURITY;

--
-- Name: ai_credit_movements; Type: TABLE; Schema: public; Owner: -
--

CREATE TABLE public.ai_credit_movements (
    id uuid DEFAULT gen_random_uuid() NOT NULL,
    user_id uuid NOT NULL,
    movement_type text NOT NULL,
    amount_tokens bigint NOT NULL,
    source text NOT NULL,
    source_ref text,
    reason text,
    actor text,
    idempotency_key text NOT NULL,
    balance_after bigint NOT NULL,
    created_at timestamp with time zone DEFAULT now() NOT NULL,
    CONSTRAINT ai_credit_movements_actor_check CHECK (((actor IS NULL) OR ((char_length(actor) >= 1) AND (char_length(actor) <= 100)))),
    CONSTRAINT ai_credit_movements_amount_tokens_check CHECK (((amount_tokens <> 0) AND (abs(amount_tokens) <= 1000000000))),
    CONSTRAINT ai_credit_movements_balance_after_check CHECK ((balance_after >= 0)),
    CONSTRAINT ai_credit_movements_check CHECK (((movement_type <> ALL (ARRAY['opening_balance'::text, 'issuance'::text, 'refund'::text])) OR (amount_tokens > 0))),
    CONSTRAINT ai_credit_movements_check1 CHECK (((movement_type <> ALL (ARRAY['revoke'::text, 'expiry'::text])) OR (amount_tokens < 0))),
    CONSTRAINT ai_credit_movements_check2 CHECK (((movement_type <> ALL (ARRAY['revoke'::text, 'adjustment'::text])) OR (reason IS NOT NULL))),
    CONSTRAINT ai_credit_movements_check3 CHECK (((source <> 'apple'::text) OR (source_ref IS NOT NULL))),
    CONSTRAINT ai_credit_movements_check4 CHECK (((movement_type <> 'opening_balance'::text) OR (source = 'migration'::text))),
    CONSTRAINT ai_credit_movements_idempotency_key_check CHECK (((char_length(idempotency_key) >= 16) AND (char_length(idempotency_key) <= 128))),
    CONSTRAINT ai_credit_movements_movement_type_check CHECK ((movement_type = ANY (ARRAY['opening_balance'::text, 'issuance'::text, 'refund'::text, 'revoke'::text, 'expiry'::text, 'adjustment'::text]))),
    CONSTRAINT ai_credit_movements_reason_check CHECK (((reason IS NULL) OR ((char_length(reason) >= 1) AND (char_length(reason) <= 200)))),
    CONSTRAINT ai_credit_movements_source_check CHECK ((source = ANY (ARRAY['apple'::text, 'admin'::text, 'system'::text, 'migration'::text]))),
    CONSTRAINT ai_credit_movements_source_ref_check CHECK (((source_ref IS NULL) OR ((char_length(source_ref) >= 1) AND (char_length(source_ref) <= 200))))
);

ALTER TABLE ONLY public.ai_credit_movements FORCE ROW LEVEL SECURITY;

--
-- Name: ai_credit_provider_attempts; Type: TABLE; Schema: public; Owner: -
--

CREATE TABLE public.ai_credit_provider_attempts (
    id uuid NOT NULL,
    reservation_id uuid NOT NULL,
    user_id uuid NOT NULL,
    attempt_number integer NOT NULL,
    provider_slot integer NOT NULL,
    provider_label text NOT NULL,
    model text NOT NULL,
    dispatch_state text DEFAULT 'created'::text NOT NULL,
    provider_request_id text,
    provider_idempotency_key text,
    http_status integer,
    error_category text,
    prompt_tokens bigint,
    completion_tokens bigint,
    total_tokens bigint,
    usage_state text DEFAULT 'unknown'::text NOT NULL,
    cost_state text DEFAULT 'unknown'::text NOT NULL,
    provider_cost_minor bigint,
    provider_cost_currency text,
    evidence_ref text,
    anomaly boolean DEFAULT false NOT NULL,
    dispatched_at timestamp with time zone,
    headers_at timestamp with time zone,
    completed_at timestamp with time zone,
    created_at timestamp with time zone DEFAULT now() NOT NULL,
    updated_at timestamp with time zone DEFAULT now() NOT NULL,
    CONSTRAINT ai_credit_provider_attempts_attempt_number_check CHECK ((attempt_number > 0)),
    CONSTRAINT ai_credit_provider_attempts_check CHECK (((usage_state <> 'reported'::text) OR (total_tokens IS NOT NULL))),
    CONSTRAINT ai_credit_provider_attempts_check1 CHECK (((usage_state <> ALL (ARRAY['unknown'::text, 'unavailable'::text])) OR ((prompt_tokens IS NULL) AND (completion_tokens IS NULL) AND (total_tokens IS NULL)))),
    CONSTRAINT ai_credit_provider_attempts_check2 CHECK (((cost_state <> 'unknown'::text) OR (provider_cost_minor IS NULL))),
    CONSTRAINT ai_credit_provider_attempts_check3 CHECK (((cost_state <> ALL (ARRAY['estimated'::text, 'reported'::text, 'billed'::text])) OR ((provider_cost_minor IS NOT NULL) AND (provider_cost_currency IS NOT NULL)))),
    CONSTRAINT ai_credit_provider_attempts_check4 CHECK (((dispatch_state = 'created'::text) OR (dispatched_at IS NOT NULL))),
    CONSTRAINT ai_credit_provider_attempts_check5 CHECK (((dispatch_state <> ALL (ARRAY['accepted'::text, 'completed'::text])) OR (headers_at IS NOT NULL))),
    CONSTRAINT ai_credit_provider_attempts_check6 CHECK (((dispatch_state <> ALL (ARRAY['completed'::text, 'rejected'::text, 'reconciled'::text])) OR (completed_at IS NOT NULL))),
    CONSTRAINT ai_credit_provider_attempts_completion_tokens_check CHECK (((completion_tokens IS NULL) OR (completion_tokens >= 0))),
    CONSTRAINT ai_credit_provider_attempts_cost_state_check CHECK ((cost_state = ANY (ARRAY['unknown'::text, 'estimated'::text, 'reported'::text, 'billed'::text, 'non_billable_proven'::text]))),
    CONSTRAINT ai_credit_provider_attempts_dispatch_state_check CHECK ((dispatch_state = ANY (ARRAY['created'::text, 'dispatching'::text, 'accepted'::text, 'completed'::text, 'rejected'::text, 'unknown'::text, 'reconciled'::text]))),
    CONSTRAINT ai_credit_provider_attempts_error_category_check CHECK (((error_category IS NULL) OR (char_length(error_category) <= 100))),
    CONSTRAINT ai_credit_provider_attempts_evidence_ref_check CHECK (((evidence_ref IS NULL) OR (char_length(evidence_ref) <= 500))),
    CONSTRAINT ai_credit_provider_attempts_http_status_check CHECK (((http_status IS NULL) OR ((http_status >= 100) AND (http_status <= 599)))),
    CONSTRAINT ai_credit_provider_attempts_model_check CHECK (((char_length(model) >= 1) AND (char_length(model) <= 200))),
    CONSTRAINT ai_credit_provider_attempts_prompt_tokens_check CHECK (((prompt_tokens IS NULL) OR (prompt_tokens >= 0))),
    CONSTRAINT ai_credit_provider_attempts_provider_cost_currency_check CHECK (((provider_cost_currency IS NULL) OR (provider_cost_currency ~ '^[A-Z]{3}$'::text))),
    CONSTRAINT ai_credit_provider_attempts_provider_cost_minor_check CHECK (((provider_cost_minor IS NULL) OR (provider_cost_minor >= 0))),
    CONSTRAINT ai_credit_provider_attempts_provider_idempotency_key_check CHECK (((provider_idempotency_key IS NULL) OR ((char_length(provider_idempotency_key) >= 16) AND (char_length(provider_idempotency_key) <= 128)))),
    CONSTRAINT ai_credit_provider_attempts_provider_label_check CHECK (((char_length(provider_label) >= 1) AND (char_length(provider_label) <= 64))),
    CONSTRAINT ai_credit_provider_attempts_provider_request_id_check CHECK (((provider_request_id IS NULL) OR (char_length(provider_request_id) <= 200))),
    CONSTRAINT ai_credit_provider_attempts_provider_slot_check CHECK (((provider_slot >= 1) AND (provider_slot <= 3))),
    CONSTRAINT ai_credit_provider_attempts_total_tokens_check CHECK (((total_tokens IS NULL) OR (total_tokens >= 0))),
    CONSTRAINT ai_credit_provider_attempts_usage_state_check CHECK ((usage_state = ANY (ARRAY['unknown'::text, 'reported'::text, 'unavailable'::text, 'conflicting'::text])))
);

ALTER TABLE ONLY public.ai_credit_provider_attempts FORCE ROW LEVEL SECURITY;

--
-- Name: ai_credits; Type: TABLE; Schema: public; Owner: -
--

CREATE TABLE public.ai_credits (
    user_id uuid NOT NULL,
    tokens_remaining bigint DEFAULT 0 NOT NULL,
    updated_at timestamp with time zone DEFAULT now() NOT NULL,
    tokens_reserved bigint DEFAULT 0 NOT NULL,
    CONSTRAINT ai_credits_tokens_remaining_check CHECK ((tokens_remaining >= 0)),
    CONSTRAINT ai_credits_tokens_reserved_check CHECK ((tokens_reserved >= 0))
);

--
-- Name: ai_feature_switches; Type: TABLE; Schema: public; Owner: -
--

CREATE TABLE public.ai_feature_switches (
    kind text NOT NULL,
    enabled boolean DEFAULT true NOT NULL,
    reason text,
    updated_by uuid,
    updated_at timestamp with time zone DEFAULT now() NOT NULL,
    CONSTRAINT ai_feature_switches_check CHECK ((enabled OR (reason IS NOT NULL))),
    CONSTRAINT ai_feature_switches_kind_check CHECK ((kind = ANY (ARRAY['ai-coach'::text, 'ai-coach-memory'::text, 'ai-log-parse'::text, 'ai-meal-suggest'::text, 'ai-smart-nudges'::text, 'ai-weekly-review'::text, 'body-check'::text, 'scan-food'::text]))),
    CONSTRAINT ai_feature_switches_reason_check CHECK (((reason IS NULL) OR ((char_length(reason) >= 3) AND (char_length(reason) <= 200))))
);

ALTER TABLE ONLY public.ai_feature_switches FORCE ROW LEVEL SECURITY;

--
-- Name: ai_messages; Type: TABLE; Schema: public; Owner: -
--

CREATE TABLE public.ai_messages (
    id uuid DEFAULT gen_random_uuid() NOT NULL,
    conversation_id uuid NOT NULL,
    role text DEFAULT 'user'::text NOT NULL,
    content text DEFAULT ''::text NOT NULL,
    created_at timestamp with time zone DEFAULT now() NOT NULL
);

--
-- Name: ai_operation_results; Type: TABLE; Schema: public; Owner: -
--

CREATE TABLE public.ai_operation_results (
    reservation_id uuid NOT NULL,
    user_id uuid NOT NULL,
    kind text NOT NULL,
    body_ciphertext bytea NOT NULL,
    body_sha256 text NOT NULL,
    key_id text NOT NULL,
    created_at timestamp with time zone DEFAULT now() NOT NULL,
    expires_at timestamp with time zone DEFAULT (now() + '24:00:00'::interval) NOT NULL,
    CONSTRAINT ai_operation_results_body_ciphertext_check CHECK (((octet_length(body_ciphertext) >= 29) AND (octet_length(body_ciphertext) <= 98304))),
    CONSTRAINT ai_operation_results_body_sha256_check CHECK ((body_sha256 ~ '^[0-9a-f]{64}$'::text)),
    CONSTRAINT ai_operation_results_check CHECK (((expires_at > created_at) AND (expires_at <= (created_at + '24:00:00'::interval)))),
    CONSTRAINT ai_operation_results_key_id_check CHECK ((key_id ~ '^[A-Za-z0-9._-]{1,32}$'::text)),
    CONSTRAINT ai_operation_results_kind_check CHECK ((kind = ANY (ARRAY['scan-food'::text, 'ai-meal-suggest'::text, 'ai-weekly-review'::text, 'body-check'::text, 'ai-log-parse'::text, 'ai-smart-nudges'::text, 'ai-coach-memory'::text])))
);

ALTER TABLE ONLY public.ai_operation_results FORCE ROW LEVEL SECURITY;

--
-- Name: ai_usage; Type: TABLE; Schema: public; Owner: -
--

CREATE TABLE public.ai_usage (
    user_id uuid NOT NULL,
    day date NOT NULL,
    kind text NOT NULL,
    calls integer DEFAULT 0 NOT NULL,
    tokens bigint DEFAULT 0 NOT NULL,
    overage_tokens bigint DEFAULT 0 NOT NULL
);

--
-- Name: app_roles; Type: TABLE; Schema: public; Owner: -
--

CREATE TABLE public.app_roles (
    user_id uuid NOT NULL,
    role text NOT NULL,
    granted_by uuid,
    granted_at timestamp with time zone DEFAULT now() NOT NULL,
    CONSTRAINT app_roles_role_check CHECK ((role = ANY (ARRAY['moderator'::text, 'admin'::text])))
);

--
-- Name: awards; Type: TABLE; Schema: public; Owner: -
--

CREATE TABLE public.awards (
    id uuid DEFAULT gen_random_uuid() NOT NULL,
    user_id uuid NOT NULL,
    award_type text NOT NULL,
    award_key text NOT NULL,
    title text NOT NULL,
    description text DEFAULT ''::text NOT NULL,
    icon text DEFAULT 'trophy'::text NOT NULL,
    tier text DEFAULT 'bronze'::text NOT NULL,
    earned_at timestamp with time zone DEFAULT now() NOT NULL,
    metadata jsonb DEFAULT '{}'::jsonb,
    created_at timestamp with time zone DEFAULT now() NOT NULL
);

--
-- Name: biometric_samples; Type: TABLE; Schema: public; Owner: -
--

CREATE TABLE public.biometric_samples (
    id uuid DEFAULT gen_random_uuid() NOT NULL,
    user_id uuid NOT NULL,
    date_time timestamp with time zone DEFAULT now() NOT NULL,
    source text DEFAULT 'manual'::text NOT NULL,
    hr_bpm numeric,
    hrv_rmssd_ms numeric,
    spo2_pct numeric,
    vo2max_mlkgmin numeric,
    resp_rate_rpm numeric,
    confidence numeric DEFAULT 1.0,
    notes text DEFAULT ''::text,
    created_at timestamp with time zone DEFAULT now() NOT NULL,
    hrv_sdnn_ms numeric,
    external_id text,
    soreness_1_10 numeric,
    illness_flag boolean DEFAULT false NOT NULL
);

--
-- Name: body_checks; Type: TABLE; Schema: public; Owner: -
--

CREATE TABLE public.body_checks (
    id uuid DEFAULT gen_random_uuid() NOT NULL,
    user_id uuid NOT NULL,
    photo_id uuid NOT NULL,
    date date DEFAULT CURRENT_DATE NOT NULL,
    body_fat_pct numeric(4,1) NOT NULL,
    body_fat_low numeric(4,1) NOT NULL,
    body_fat_high numeric(4,1) NOT NULL,
    confidence text NOT NULL,
    note text DEFAULT ''::text NOT NULL,
    created_at timestamp with time zone DEFAULT now() NOT NULL,
    CONSTRAINT body_checks_body_fat_high_check CHECK (((body_fat_high >= (3)::numeric) AND (body_fat_high <= (60)::numeric))),
    CONSTRAINT body_checks_body_fat_low_check CHECK (((body_fat_low >= (3)::numeric) AND (body_fat_low <= (60)::numeric))),
    CONSTRAINT body_checks_body_fat_pct_check CHECK (((body_fat_pct >= (3)::numeric) AND (body_fat_pct <= (60)::numeric))),
    CONSTRAINT body_checks_check CHECK (((body_fat_low <= body_fat_pct) AND (body_fat_pct <= body_fat_high))),
    CONSTRAINT body_checks_confidence_check CHECK ((confidence = ANY (ARRAY['low'::text, 'medium'::text, 'high'::text]))),
    CONSTRAINT body_checks_note_check CHECK ((char_length(note) <= 280))
);

--
-- Name: body_measurements; Type: TABLE; Schema: public; Owner: -
--

CREATE TABLE public.body_measurements (
    id uuid DEFAULT gen_random_uuid() NOT NULL,
    user_id uuid NOT NULL,
    date date NOT NULL,
    neck_cm numeric,
    shoulders_cm numeric,
    chest_cm numeric,
    waist_cm numeric,
    hips_cm numeric,
    bicep_left_cm numeric,
    bicep_right_cm numeric,
    thigh_left_cm numeric,
    thigh_right_cm numeric,
    calf_left_cm numeric,
    calf_right_cm numeric,
    body_fat_pct numeric,
    notes text DEFAULT ''::text,
    created_at timestamp with time zone DEFAULT now() NOT NULL,
    updated_at timestamp with time zone DEFAULT now() NOT NULL
);

--
-- Name: coach_memory; Type: TABLE; Schema: public; Owner: -
--

CREATE TABLE public.coach_memory (
    id uuid DEFAULT gen_random_uuid() NOT NULL,
    user_id uuid NOT NULL,
    kind text NOT NULL,
    fact text NOT NULL,
    first_seen timestamp with time zone DEFAULT now() NOT NULL,
    last_confirmed timestamp with time zone DEFAULT now() NOT NULL,
    source_excerpt text,
    CONSTRAINT coach_memory_fact_check CHECK (((length(fact) >= 3) AND (length(fact) <= 300))),
    CONSTRAINT coach_memory_kind_check CHECK ((kind = ANY (ARRAY['constraint'::text, 'preference'::text, 'goal'::text, 'context'::text])))
);

--
-- Name: community_art; Type: TABLE; Schema: public; Owner: -
--

CREATE TABLE public.community_art (
    id uuid DEFAULT gen_random_uuid() NOT NULL,
    kind text NOT NULL,
    style text NOT NULL,
    tags text[] DEFAULT '{}'::text[] NOT NULL,
    path text NOT NULL,
    alt_en text NOT NULL,
    alt_vi text NOT NULL,
    active boolean DEFAULT true NOT NULL,
    sort integer DEFAULT 0 NOT NULL,
    created_at timestamp with time zone DEFAULT now() NOT NULL,
    CONSTRAINT community_art_alt_en_check CHECK (((char_length(btrim(alt_en)) >= 1) AND (char_length(btrim(alt_en)) <= 200))),
    CONSTRAINT community_art_alt_vi_check CHECK (((char_length(btrim(alt_vi)) >= 1) AND (char_length(btrim(alt_vi)) <= 200))),
    CONSTRAINT community_art_kind_check CHECK ((kind = ANY (ARRAY['workout'::text, 'progress'::text, 'recipe'::text]))),
    CONSTRAINT community_art_path_check CHECK (((path ~ '^[a-z0-9][a-z0-9/_.-]{0,199}$'::text) AND (path !~~ '%..%'::text))),
    CONSTRAINT community_art_style_check CHECK ((style ~ '^[a-z][a-z0-9_]{0,23}$'::text))
);

--
-- Name: community_blocks; Type: TABLE; Schema: public; Owner: -
--

CREATE TABLE public.community_blocks (
    blocker_id uuid DEFAULT auth.uid() NOT NULL,
    blocked_id uuid NOT NULL,
    created_at timestamp with time zone DEFAULT now() NOT NULL,
    CONSTRAINT community_blocks_check CHECK ((blocker_id <> blocked_id))
);

--
-- Name: community_challenge_members; Type: TABLE; Schema: public; Owner: -
--

CREATE TABLE public.community_challenge_members (
    challenge_id uuid NOT NULL,
    user_id uuid DEFAULT auth.uid() NOT NULL,
    joined_at timestamp with time zone DEFAULT now() NOT NULL,
    claimed_at timestamp with time zone,
    offset_min integer DEFAULT 0 NOT NULL,
    CONSTRAINT community_challenge_members_offset_min_check CHECK (((offset_min >= '-720'::integer) AND (offset_min <= 840)))
);

--
-- Name: community_challenges; Type: TABLE; Schema: public; Owner: -
--

CREATE TABLE public.community_challenges (
    id uuid DEFAULT gen_random_uuid() NOT NULL,
    title text NOT NULL,
    description text DEFAULT ''::text NOT NULL,
    kind text DEFAULT 'workout_days'::text NOT NULL,
    target integer NOT NULL,
    starts_on date NOT NULL,
    ends_on date NOT NULL,
    reward_coins integer DEFAULT 0 NOT NULL,
    created_at timestamp with time zone DEFAULT now() NOT NULL,
    title_en text,
    description_en text,
    CONSTRAINT community_challenges_check CHECK ((ends_on >= starts_on)),
    CONSTRAINT community_challenges_check1 CHECK ((((ends_on - starts_on) + 1) >= target)),
    CONSTRAINT community_challenges_description_check CHECK ((char_length(description) <= 400)),
    CONSTRAINT community_challenges_description_en_check CHECK (((description_en IS NULL) OR (char_length(description_en) <= 400))),
    CONSTRAINT community_challenges_kind_check CHECK ((kind = 'workout_days'::text)),
    CONSTRAINT community_challenges_reward_coins_check CHECK (((reward_coins >= 0) AND (reward_coins <= 800))),
    CONSTRAINT community_challenges_target_check CHECK (((target >= 1) AND (target <= 365))),
    CONSTRAINT community_challenges_title_check CHECK (((char_length(btrim(title)) >= 1) AND (char_length(btrim(title)) <= 60))),
    CONSTRAINT community_challenges_title_en_check CHECK (((title_en IS NULL) OR ((char_length(btrim(title_en)) >= 1) AND (char_length(btrim(title_en)) <= 60))))
);

--
-- Name: community_comment_mentions; Type: TABLE; Schema: public; Owner: -
--

CREATE TABLE public.community_comment_mentions (
    comment_id uuid NOT NULL,
    user_id uuid NOT NULL
);

--
-- Name: community_comments; Type: TABLE; Schema: public; Owner: -
--

CREATE TABLE public.community_comments (
    id uuid DEFAULT gen_random_uuid() NOT NULL,
    post_id uuid NOT NULL,
    author_id uuid DEFAULT auth.uid() NOT NULL,
    body text NOT NULL,
    hidden boolean DEFAULT false NOT NULL,
    created_at timestamp with time zone DEFAULT now() NOT NULL,
    parent_id uuid,
    removed_at timestamp with time zone,
    removed_by uuid,
    CONSTRAINT community_comments_body_check CHECK (((char_length(btrim(body)) >= 1) AND (char_length(btrim(body)) <= 500))),
    CONSTRAINT community_comments_parent_not_self CHECK (((parent_id IS NULL) OR (parent_id <> id))),
    CONSTRAINT community_comments_removed_is_hidden CHECK (((removed_at IS NULL) OR hidden))
);

--
-- Name: community_follows; Type: TABLE; Schema: public; Owner: -
--

CREATE TABLE public.community_follows (
    follower_id uuid DEFAULT auth.uid() NOT NULL,
    followee_id uuid NOT NULL,
    created_at timestamp with time zone DEFAULT now() NOT NULL,
    CONSTRAINT community_follows_check CHECK ((follower_id <> followee_id))
);

--
-- Name: community_likes; Type: TABLE; Schema: public; Owner: -
--

CREATE TABLE public.community_likes (
    post_id uuid NOT NULL,
    user_id uuid DEFAULT auth.uid() NOT NULL,
    created_at timestamp with time zone DEFAULT now() NOT NULL
);

--
-- Name: community_mutes; Type: TABLE; Schema: public; Owner: -
--

CREATE TABLE public.community_mutes (
    user_id uuid DEFAULT auth.uid() NOT NULL,
    muted_id uuid NOT NULL,
    until timestamp with time zone DEFAULT (now() + '30 days'::interval) NOT NULL,
    created_at timestamp with time zone DEFAULT now() NOT NULL,
    CONSTRAINT community_mutes_not_self CHECK ((user_id <> muted_id))
);

--
-- Name: community_notifications; Type: TABLE; Schema: public; Owner: -
--

CREATE TABLE public.community_notifications (
    id uuid DEFAULT gen_random_uuid() NOT NULL,
    user_id uuid NOT NULL,
    actor_id uuid,
    kind text NOT NULL,
    post_id uuid,
    comment_id uuid,
    created_at timestamp with time zone DEFAULT now() NOT NULL,
    read_at timestamp with time zone,
    challenge_id uuid,
    milestone smallint,
    payload jsonb DEFAULT '{}'::jsonb NOT NULL,
    CONSTRAINT community_notifications_check CHECK ((user_id <> actor_id)),
    CONSTRAINT community_notifications_comment_kinds CHECK (((kind = ANY (ARRAY['comment'::text, 'reply'::text, 'mention'::text])) = (comment_id IS NOT NULL))),
    CONSTRAINT community_notifications_kind_check CHECK ((kind = ANY (ARRAY['like'::text, 'comment'::text, 'follow'::text, 'reply'::text, 'mention'::text, 'save'::text, 'try'::text, 'challenge_milestone'::text, 'moderation'::text]))),
    CONSTRAINT community_notifications_milestone_check CHECK ((milestone = ANY (ARRAY[50, 100]))),
    CONSTRAINT community_notifications_milestone_kinds CHECK (((kind = 'challenge_milestone'::text) = ((challenge_id IS NOT NULL) AND (milestone IS NOT NULL)))),
    CONSTRAINT community_notifications_post_kinds CHECK (((kind = ANY (ARRAY['follow'::text, 'challenge_milestone'::text])) = (post_id IS NULL))),
    CONSTRAINT community_notifications_system_kinds CHECK (((kind = ANY (ARRAY['challenge_milestone'::text, 'moderation'::text])) = (actor_id IS NULL)))
);

--
-- Name: community_post_hides; Type: TABLE; Schema: public; Owner: -
--

CREATE TABLE public.community_post_hides (
    user_id uuid DEFAULT auth.uid() NOT NULL,
    post_id uuid NOT NULL,
    created_at timestamp with time zone DEFAULT now() NOT NULL
);

--
-- Name: community_post_tries; Type: TABLE; Schema: public; Owner: -
--

CREATE TABLE public.community_post_tries (
    post_id uuid NOT NULL,
    user_id uuid DEFAULT auth.uid() NOT NULL,
    tried_at timestamp with time zone DEFAULT now() NOT NULL
);

--
-- Name: community_posts; Type: TABLE; Schema: public; Owner: -
--

CREATE TABLE public.community_posts (
    id uuid DEFAULT gen_random_uuid() NOT NULL,
    author_id uuid NOT NULL,
    kind text NOT NULL,
    source_id uuid,
    payload jsonb NOT NULL,
    caption text DEFAULT ''::text NOT NULL,
    visibility text DEFAULT 'public'::text NOT NULL,
    like_count integer DEFAULT 0 NOT NULL,
    comment_count integer DEFAULT 0 NOT NULL,
    save_count integer DEFAULT 0 NOT NULL,
    hidden boolean DEFAULT false NOT NULL,
    created_at timestamp with time zone DEFAULT now() NOT NULL,
    image_source text DEFAULT 'library'::text NOT NULL,
    art_id uuid,
    comments_off boolean DEFAULT false NOT NULL,
    removed_at timestamp with time zone,
    removed_by uuid,
    try_count integer DEFAULT 0 NOT NULL,
    useful_score integer DEFAULT 0 NOT NULL,
    CONSTRAINT community_posts_caption_check CHECK ((char_length(caption) <= 500)),
    CONSTRAINT community_posts_image_source_check CHECK ((image_source = 'library'::text)),
    CONSTRAINT community_posts_kind_check CHECK ((kind = ANY (ARRAY['workout'::text, 'progress'::text, 'recipe'::text]))),
    CONSTRAINT community_posts_removed_is_hidden CHECK (((removed_at IS NULL) OR hidden)),
    CONSTRAINT community_posts_visibility_check CHECK ((visibility = ANY (ARRAY['public'::text, 'followers'::text])))
);

--
-- Name: community_profiles; Type: TABLE; Schema: public; Owner: -
--

CREATE TABLE public.community_profiles (
    user_id uuid NOT NULL,
    handle text NOT NULL,
    display_name text NOT NULL,
    bio text DEFAULT ''::text NOT NULL,
    mascot_id text,
    is_official boolean DEFAULT false NOT NULL,
    created_at timestamp with time zone DEFAULT now() NOT NULL,
    updated_at timestamp with time zone DEFAULT now() NOT NULL,
    display_name_folded text GENERATED ALWAYS AS (public.community_fold(display_name)) STORED,
    CONSTRAINT community_profiles_bio_check CHECK ((char_length(bio) <= 160)),
    CONSTRAINT community_profiles_display_name_check CHECK (((char_length(btrim(display_name)) >= 1) AND (char_length(btrim(display_name)) <= 40))),
    CONSTRAINT community_profiles_handle_check CHECK ((handle ~ '^[a-z0-9_.]{3,24}$'::text))
);

--
-- Name: community_reports; Type: TABLE; Schema: public; Owner: -
--

CREATE TABLE public.community_reports (
    id uuid DEFAULT gen_random_uuid() NOT NULL,
    reporter_id uuid DEFAULT auth.uid() NOT NULL,
    post_id uuid,
    comment_id uuid,
    reported_user_id uuid,
    reason text NOT NULL,
    note text DEFAULT ''::text NOT NULL,
    status text DEFAULT 'open'::text NOT NULL,
    created_at timestamp with time zone DEFAULT now() NOT NULL,
    counted boolean DEFAULT false NOT NULL,
    CONSTRAINT community_reports_check CHECK ((num_nonnulls(post_id, comment_id, reported_user_id) >= 1)),
    CONSTRAINT community_reports_note_check CHECK ((char_length(note) <= 500)),
    CONSTRAINT community_reports_reason_check CHECK ((reason = ANY (ARRAY['spam'::text, 'harassment'::text, 'inappropriate'::text, 'misleading'::text, 'other'::text]))),
    CONSTRAINT community_reports_status_check CHECK ((status = ANY (ARRAY['open'::text, 'actioned'::text, 'dismissed'::text])))
);

--
-- Name: community_restrictions; Type: TABLE; Schema: public; Owner: -
--

CREATE TABLE public.community_restrictions (
    user_id uuid NOT NULL,
    until timestamp with time zone NOT NULL,
    reason text DEFAULT ''::text NOT NULL,
    created_by uuid NOT NULL,
    created_at timestamp with time zone DEFAULT now() NOT NULL,
    CONSTRAINT community_restrictions_reason_check CHECK ((char_length(reason) <= 500))
);

--
-- Name: community_review_requests; Type: TABLE; Schema: public; Owner: -
--

CREATE TABLE public.community_review_requests (
    id uuid DEFAULT gen_random_uuid() NOT NULL,
    requester_id uuid NOT NULL,
    post_id uuid,
    comment_id uuid,
    status text DEFAULT 'open'::text NOT NULL,
    created_at timestamp with time zone DEFAULT now() NOT NULL,
    message text DEFAULT ''::text NOT NULL,
    decided_by uuid,
    decided_at timestamp with time zone,
    CONSTRAINT community_review_requests_message_check CHECK ((char_length(message) <= 500)),
    CONSTRAINT community_review_requests_one_target CHECK ((num_nonnulls(post_id, comment_id) = 1)),
    CONSTRAINT community_review_requests_status_check CHECK ((status = ANY (ARRAY['open'::text, 'restored'::text, 'upheld'::text])))
);

--
-- Name: community_saves; Type: TABLE; Schema: public; Owner: -
--

CREATE TABLE public.community_saves (
    post_id uuid NOT NULL,
    user_id uuid DEFAULT auth.uid() NOT NULL,
    created_at timestamp with time zone DEFAULT now() NOT NULL
);

--
-- Name: community_settings; Type: TABLE; Schema: public; Owner: -
--

CREATE TABLE public.community_settings (
    user_id uuid DEFAULT auth.uid() NOT NULL,
    default_visibility text DEFAULT 'public'::text NOT NULL,
    updated_at timestamp with time zone DEFAULT now() NOT NULL,
    show_badges boolean DEFAULT false NOT NULL,
    notify_likes boolean DEFAULT true NOT NULL,
    notify_comments boolean DEFAULT true NOT NULL,
    notify_mentions boolean DEFAULT true NOT NULL,
    notify_follows boolean DEFAULT true NOT NULL,
    notify_saves boolean DEFAULT true NOT NULL,
    notify_tries boolean DEFAULT true NOT NULL,
    notify_challenges boolean DEFAULT true NOT NULL,
    discover_kinds text[] DEFAULT ARRAY['workout'::text, 'progress'::text, 'recipe'::text] NOT NULL,
    dm_from text DEFAULT 'everyone'::text NOT NULL,
    CONSTRAINT community_settings_default_visibility_check CHECK ((default_visibility = ANY (ARRAY['public'::text, 'followers'::text]))),
    CONSTRAINT community_settings_discover_kinds_check CHECK (((cardinality(discover_kinds) >= 1) AND (discover_kinds <@ ARRAY['workout'::text, 'progress'::text, 'recipe'::text]))),
    CONSTRAINT community_settings_dm_from_check CHECK ((dm_from = ANY (ARRAY['everyone'::text, 'following'::text, 'nobody'::text])))
);

--
-- Name: daily_logs; Type: TABLE; Schema: public; Owner: -
--

CREATE TABLE public.daily_logs (
    id uuid DEFAULT gen_random_uuid() NOT NULL,
    user_id uuid NOT NULL,
    date date NOT NULL,
    kcal numeric DEFAULT 0,
    protein_g numeric DEFAULT 0,
    carbs_g numeric DEFAULT 0,
    fat_g numeric DEFAULT 0,
    fiber_g numeric DEFAULT 0,
    steps integer DEFAULT 0,
    active_minutes integer DEFAULT 0,
    active_kcal numeric DEFAULT 0,
    sleep_duration_min integer DEFAULT 0,
    sleep_quality numeric DEFAULT 0,
    workout_count integer DEFAULT 0,
    volume_load numeric DEFAULT 0,
    supplement_taken integer DEFAULT 0,
    supplement_planned integer DEFAULT 0,
    readiness_score numeric,
    readiness_status text,
    readiness_explain text DEFAULT ''::text,
    readiness_recommendation text DEFAULT ''::text,
    acwr numeric,
    created_at timestamp with time zone DEFAULT now() NOT NULL,
    updated_at timestamp with time zone DEFAULT now() NOT NULL,
    water_ml numeric DEFAULT 0
);

--
-- Name: dm_threads; Type: TABLE; Schema: public; Owner: -
--

CREATE TABLE public.dm_threads (
    id uuid DEFAULT gen_random_uuid() NOT NULL,
    user_a uuid NOT NULL,
    user_b uuid NOT NULL,
    started_by uuid NOT NULL,
    created_at timestamp with time zone DEFAULT now() NOT NULL,
    last_message_at timestamp with time zone,
    last_text text DEFAULT ''::text NOT NULL,
    last_sender uuid,
    CONSTRAINT dm_threads_check CHECK ((user_a < user_b)),
    CONSTRAINT dm_threads_check1 CHECK (((started_by = user_a) OR (started_by = user_b)))
);

--
-- Name: edge_rate_limit_buckets; Type: TABLE; Schema: public; Owner: -
--

CREATE TABLE public.edge_rate_limit_buckets (
    bucket text NOT NULL,
    window_start timestamp with time zone NOT NULL,
    attempts integer DEFAULT 0 NOT NULL,
    updated_at timestamp with time zone DEFAULT now() NOT NULL,
    CONSTRAINT edge_rate_limit_buckets_attempts_check CHECK ((attempts >= 0)),
    CONSTRAINT edge_rate_limit_buckets_bucket_check CHECK (((char_length(bucket) >= 1) AND (char_length(bucket) <= 128)))
);

ALTER TABLE ONLY public.edge_rate_limit_buckets FORCE ROW LEVEL SECURITY;

--
-- Name: entitlements; Type: TABLE; Schema: public; Owner: -
--

CREATE TABLE public.entitlements (
    user_id uuid NOT NULL,
    tier text DEFAULT 'free'::text NOT NULL,
    store text,
    store_txn_id text,
    expires_at timestamp with time zone,
    updated_at timestamp with time zone DEFAULT now() NOT NULL,
    CONSTRAINT entitlements_tier_check CHECK ((tier = ANY (ARRAY['free'::text, 'plus'::text, 'max'::text])))
);

--
-- Name: exercise_favorites; Type: TABLE; Schema: public; Owner: -
--

CREATE TABLE public.exercise_favorites (
    user_id uuid NOT NULL,
    exercise_id uuid NOT NULL,
    is_favorite boolean DEFAULT true NOT NULL,
    updated_at timestamp with time zone DEFAULT now() NOT NULL
);

--
-- Name: exercise_guide_content; Type: TABLE; Schema: public; Owner: -
--

CREATE TABLE public.exercise_guide_content (
    id uuid DEFAULT gen_random_uuid() NOT NULL,
    exercise_id uuid NOT NULL,
    locale text NOT NULL,
    form_cues text[] DEFAULT '{}'::text[] NOT NULL,
    common_mistakes text[] DEFAULT '{}'::text[] NOT NULL,
    created_at timestamp with time zone DEFAULT now() NOT NULL,
    updated_at timestamp with time zone DEFAULT now() NOT NULL,
    instructions text[] DEFAULT '{}'::text[] NOT NULL,
    CONSTRAINT exercise_guide_content_locale_check CHECK ((locale = ANY (ARRAY['vi'::text, 'en'::text])))
);

--
-- Name: exercise_media; Type: TABLE; Schema: public; Owner: -
--

CREATE TABLE public.exercise_media (
    id uuid DEFAULT gen_random_uuid() NOT NULL,
    exercise_id uuid NOT NULL,
    kind text NOT NULL,
    uri text NOT NULL,
    "position" integer DEFAULT 0 NOT NULL,
    duration_s numeric,
    poster_uri text,
    alt text,
    created_at timestamp with time zone DEFAULT now() NOT NULL,
    updated_at timestamp with time zone DEFAULT now() NOT NULL,
    CONSTRAINT exercise_media_alt_check CHECK (((alt IS NULL) OR (length(TRIM(BOTH FROM alt)) > 0))),
    CONSTRAINT exercise_media_duration_s_check CHECK (((duration_s IS NULL) OR (duration_s > (0)::numeric))),
    CONSTRAINT exercise_media_image_has_no_video_fields CHECK (((kind <> 'image'::text) OR ((duration_s IS NULL) AND (poster_uri IS NULL)))),
    CONSTRAINT exercise_media_kind_check CHECK ((kind = ANY (ARRAY['image'::text, 'video'::text]))),
    CONSTRAINT exercise_media_position_check CHECK (("position" >= 0)),
    CONSTRAINT exercise_media_uri_check CHECK ((length(TRIM(BOTH FROM uri)) > 0))
);

--
-- Name: exercise_media_content; Type: TABLE; Schema: public; Owner: -
--

CREATE TABLE public.exercise_media_content (
    id uuid DEFAULT gen_random_uuid() NOT NULL,
    media_id uuid NOT NULL,
    locale text NOT NULL,
    title text NOT NULL,
    description text DEFAULT ''::text NOT NULL,
    created_at timestamp with time zone DEFAULT now() NOT NULL,
    updated_at timestamp with time zone DEFAULT now() NOT NULL,
    CONSTRAINT exercise_media_content_locale_check CHECK ((locale = ANY (ARRAY['vi'::text, 'en'::text]))),
    CONSTRAINT exercise_media_content_title_check CHECK ((length(TRIM(BOTH FROM title)) > 0))
);

--
-- Name: exercises; Type: TABLE; Schema: public; Owner: -
--

CREATE TABLE public.exercises (
    id uuid DEFAULT gen_random_uuid() NOT NULL,
    user_id uuid,
    name text NOT NULL,
    muscle_group text DEFAULT ''::text NOT NULL,
    equipment text DEFAULT ''::text,
    form_cues text[] DEFAULT '{}'::text[],
    common_mistakes text[] DEFAULT '{}'::text[],
    video_url text DEFAULT ''::text,
    created_at timestamp with time zone DEFAULT now() NOT NULL,
    updated_at timestamp with time zone DEFAULT now() NOT NULL,
    exercise_kind text,
    name_vi text,
    name_en text,
    name_es text,
    source text,
    source_ref text,
    search_text text,
    instructions_en text[],
    image_paths text[],
    CONSTRAINT exercises_exercise_kind_check CHECK (((exercise_kind IS NULL) OR (exercise_kind = ANY (ARRAY['compound'::text, 'isolation'::text, 'bodyweight'::text, 'timed'::text]))))
);

--
-- Name: food_items; Type: TABLE; Schema: public; Owner: -
--

CREATE TABLE public.food_items (
    id uuid DEFAULT gen_random_uuid() NOT NULL,
    user_id uuid,
    name text NOT NULL,
    brand text DEFAULT ''::text,
    serving_g numeric DEFAULT 100 NOT NULL,
    kcal numeric DEFAULT 0 NOT NULL,
    protein_g numeric DEFAULT 0 NOT NULL,
    carbs_g numeric DEFAULT 0 NOT NULL,
    fat_g numeric DEFAULT 0 NOT NULL,
    fiber_g numeric DEFAULT 0 NOT NULL,
    tags text[] DEFAULT '{}'::text[],
    created_at timestamp with time zone DEFAULT now() NOT NULL,
    updated_at timestamp with time zone DEFAULT now() NOT NULL,
    is_favorite boolean DEFAULT false,
    price_per_serving numeric,
    name_vi text,
    name_en text,
    name_es text,
    portion_vi text,
    portion_en text,
    portion_es text,
    source text,
    source_ref text,
    search_text text,
    is_estimate boolean DEFAULT false NOT NULL
);

--
-- Name: grocery_items; Type: TABLE; Schema: public; Owner: -
--

CREATE TABLE public.grocery_items (
    id uuid DEFAULT gen_random_uuid() NOT NULL,
    user_id uuid NOT NULL,
    name text NOT NULL,
    quantity text DEFAULT ''::text,
    category text DEFAULT 'Khác'::text,
    checked boolean DEFAULT false,
    created_at timestamp with time zone DEFAULT now() NOT NULL,
    updated_at timestamp with time zone DEFAULT now() NOT NULL,
    price numeric
);

--
-- Name: habit_nudges; Type: TABLE; Schema: public; Owner: -
--

CREATE TABLE public.habit_nudges (
    id uuid DEFAULT gen_random_uuid() NOT NULL,
    user_id uuid NOT NULL,
    type text NOT NULL,
    message text DEFAULT ''::text NOT NULL,
    priority text DEFAULT 'medium'::text,
    enabled boolean DEFAULT true,
    frequency_cap integer DEFAULT 3,
    created_at timestamp with time zone DEFAULT now() NOT NULL,
    updated_at timestamp with time zone DEFAULT now() NOT NULL
);

--
-- Name: koa_pause_log; Type: TABLE; Schema: public; Owner: -
--

CREATE TABLE public.koa_pause_log (
    user_id uuid NOT NULL,
    starts_on date NOT NULL,
    ends_on date NOT NULL,
    updated_at timestamp with time zone DEFAULT now() NOT NULL,
    CONSTRAINT koa_pause_log_range CHECK (((ends_on >= (starts_on - 1)) AND ((ends_on - starts_on) <= 13)))
);

--
-- Name: koa_pauses; Type: TABLE; Schema: public; Owner: -
--

CREATE TABLE public.koa_pauses (
    user_id uuid NOT NULL,
    starts_on date NOT NULL,
    ends_on date NOT NULL,
    updated_at timestamp with time zone DEFAULT now() NOT NULL,
    CONSTRAINT koa_pauses_range CHECK (((ends_on >= starts_on) AND ((ends_on - starts_on) <= 13)))
);

--
-- Name: mascot_inventory; Type: TABLE; Schema: public; Owner: -
--

CREATE TABLE public.mascot_inventory (
    id uuid DEFAULT gen_random_uuid() NOT NULL,
    user_id uuid NOT NULL,
    item_key text NOT NULL,
    equipped boolean DEFAULT false NOT NULL,
    purchased_at timestamp with time zone DEFAULT now() NOT NULL
);

--
-- Name: mascot_transactions; Type: TABLE; Schema: public; Owner: -
--

CREATE TABLE public.mascot_transactions (
    id uuid DEFAULT gen_random_uuid() NOT NULL,
    user_id uuid NOT NULL,
    amount integer NOT NULL,
    reason text DEFAULT ''::text NOT NULL,
    ref_key text NOT NULL,
    created_at timestamp with time zone DEFAULT now() NOT NULL
);

--
-- Name: meal_entries; Type: TABLE; Schema: public; Owner: -
--

CREATE TABLE public.meal_entries (
    id uuid DEFAULT gen_random_uuid() NOT NULL,
    user_id uuid NOT NULL,
    date_time timestamp with time zone DEFAULT now() NOT NULL,
    meal_type text DEFAULT 'snack'::text NOT NULL,
    total_kcal numeric DEFAULT 0 NOT NULL,
    total_protein_g numeric DEFAULT 0 NOT NULL,
    total_carbs_g numeric DEFAULT 0 NOT NULL,
    total_fat_g numeric DEFAULT 0 NOT NULL,
    total_fiber_g numeric DEFAULT 0 NOT NULL,
    created_at timestamp with time zone DEFAULT now() NOT NULL,
    updated_at timestamp with time zone DEFAULT now() NOT NULL
);

--
-- Name: meal_entry_items; Type: TABLE; Schema: public; Owner: -
--

CREATE TABLE public.meal_entry_items (
    id uuid DEFAULT gen_random_uuid() NOT NULL,
    meal_entry_id uuid NOT NULL,
    food_item_id uuid,
    food_name text DEFAULT ''::text NOT NULL,
    servings numeric DEFAULT 1 NOT NULL,
    kcal numeric DEFAULT 0 NOT NULL,
    protein_g numeric DEFAULT 0 NOT NULL,
    carbs_g numeric DEFAULT 0 NOT NULL,
    fat_g numeric DEFAULT 0 NOT NULL,
    fiber_g numeric DEFAULT 0 NOT NULL,
    created_at timestamp with time zone DEFAULT now() NOT NULL
);

--
-- Name: meal_plan_items; Type: TABLE; Schema: public; Owner: -
--

CREATE TABLE public.meal_plan_items (
    id uuid DEFAULT gen_random_uuid() NOT NULL,
    meal_plan_id uuid NOT NULL,
    day_index integer DEFAULT 0 NOT NULL,
    meal_type text DEFAULT 'lunch'::text NOT NULL,
    food_name text DEFAULT ''::text NOT NULL,
    serving_g numeric DEFAULT 100,
    kcal numeric DEFAULT 0,
    protein_g numeric DEFAULT 0,
    carbs_g numeric DEFAULT 0,
    fat_g numeric DEFAULT 0,
    food_item_id uuid,
    created_at timestamp with time zone DEFAULT now() NOT NULL,
    fiber_g numeric DEFAULT 0
);

--
-- Name: meal_plans; Type: TABLE; Schema: public; Owner: -
--

CREATE TABLE public.meal_plans (
    id uuid DEFAULT gen_random_uuid() NOT NULL,
    user_id uuid NOT NULL,
    name text DEFAULT 'Meal Plan'::text NOT NULL,
    goal text DEFAULT 'maintain'::text,
    meals_per_day integer DEFAULT 3,
    start_date date,
    end_date date,
    created_at timestamp with time zone DEFAULT now() NOT NULL,
    updated_at timestamp with time zone DEFAULT now() NOT NULL
);

--
-- Name: moderation_audit_log; Type: TABLE; Schema: public; Owner: -
--

CREATE TABLE public.moderation_audit_log (
    id bigint NOT NULL,
    actor_id uuid,
    actor_role text NOT NULL,
    action text NOT NULL,
    target_type text NOT NULL,
    target_id uuid NOT NULL,
    reason text DEFAULT ''::text NOT NULL,
    metadata jsonb DEFAULT '{}'::jsonb NOT NULL,
    created_at timestamp with time zone DEFAULT now() NOT NULL,
    CONSTRAINT moderation_audit_log_action_check CHECK ((action = ANY (ARRAY['HIDE_POST'::text, 'RESTORE_POST'::text, 'REMOVE_POST'::text, 'HIDE_COMMENT'::text, 'RESTORE_COMMENT'::text, 'REMOVE_COMMENT'::text, 'DISMISS_REPORT'::text, 'APPROVE_APPEAL'::text, 'REJECT_APPEAL'::text, 'ADD_IMAGE'::text, 'REMOVE_IMAGE'::text, 'RESTORE_IMAGE'::text, 'ROLE_CHANGE'::text, 'RESTRICT_USER'::text, 'UNRESTRICT_USER'::text, 'FEEDBACK_UPDATE'::text, 'REFUND_AI_CALL'::text, 'SET_AI_SWITCH'::text, 'RESET_AI_USAGE'::text]))),
    CONSTRAINT moderation_audit_log_actor_role_check CHECK ((actor_role = ANY (ARRAY['system'::text, 'moderator'::text, 'admin'::text]))),
    CONSTRAINT moderation_audit_log_reason_check CHECK ((char_length(reason) <= 500)),
    CONSTRAINT moderation_audit_log_target_type_check CHECK ((target_type = ANY (ARRAY['post'::text, 'comment'::text, 'appeal'::text, 'image'::text, 'user'::text, 'feedback'::text, 'reservation'::text, 'feature'::text])))
);

--
-- Name: moderation_audit_log_id_seq; Type: SEQUENCE; Schema: public; Owner: -
--

ALTER TABLE public.moderation_audit_log ALTER COLUMN id ADD GENERATED ALWAYS AS IDENTITY (
    SEQUENCE NAME public.moderation_audit_log_id_seq
    START WITH 1
    INCREMENT BY 1
    NO MINVALUE
    NO MAXVALUE
    CACHE 1
);

--
-- Name: plan_day_overrides; Type: TABLE; Schema: public; Owner: -
--

CREATE TABLE public.plan_day_overrides (
    user_id uuid NOT NULL,
    date date NOT NULL,
    template_id uuid,
    is_rest boolean DEFAULT false NOT NULL,
    moved_from date,
    moved_to date,
    created_at timestamp with time zone DEFAULT now() NOT NULL,
    updated_at timestamp with time zone DEFAULT now() NOT NULL,
    CONSTRAINT plan_day_overrides_moved_elsewhere CHECK ((((moved_from IS NULL) OR (moved_from <> date)) AND ((moved_to IS NULL) OR (moved_to <> date)))),
    CONSTRAINT plan_day_overrides_rest_has_no_session CHECK ((NOT (is_rest AND (template_id IS NOT NULL))))
);

--
-- Name: profiles; Type: TABLE; Schema: public; Owner: -
--

CREATE TABLE public.profiles (
    id uuid DEFAULT gen_random_uuid() NOT NULL,
    user_id uuid NOT NULL,
    name text DEFAULT ''::text NOT NULL,
    dob date,
    sex text DEFAULT 'other'::text,
    height_cm numeric DEFAULT 170,
    weight_kg numeric DEFAULT 70,
    units_weight text DEFAULT 'kg'::text,
    units_height text DEFAULT 'cm'::text,
    goal text DEFAULT 'maintain'::text,
    activity_level text DEFAULT 'moderate'::text,
    tdee_target_kcal integer DEFAULT 2200,
    macro_protein_g integer DEFAULT 150,
    macro_carbs_g integer DEFAULT 250,
    macro_fat_g integer DEFAULT 70,
    macro_fiber_g integer DEFAULT 30,
    sleep_target_hours numeric DEFAULT 8,
    sleep_target_bedtime text DEFAULT '23:00'::text,
    sleep_target_waketime text DEFAULT '07:00'::text,
    created_at timestamp with time zone DEFAULT now() NOT NULL,
    updated_at timestamp with time zone DEFAULT now() NOT NULL,
    training_level text DEFAULT 'intermediate'::text,
    work_type text DEFAULT 'sedentary'::text,
    dietary_preference text DEFAULT 'omnivore'::text,
    allergies text[] DEFAULT '{}'::text[],
    disliked_foods text[] DEFAULT '{}'::text[],
    water_target_ml integer DEFAULT 2500,
    onboarding_completed boolean DEFAULT false,
    sleep_target_bedtime_set boolean DEFAULT false NOT NULL,
    sleep_target_waketime_set boolean DEFAULT false NOT NULL,
    dob_confirmed boolean DEFAULT false NOT NULL
);

--
-- Name: progress_photos; Type: TABLE; Schema: public; Owner: -
--

CREATE TABLE public.progress_photos (
    id uuid DEFAULT gen_random_uuid() NOT NULL,
    user_id uuid NOT NULL,
    date date DEFAULT CURRENT_DATE NOT NULL,
    photo_url text NOT NULL,
    pose text DEFAULT 'front'::text,
    notes text DEFAULT ''::text,
    created_at timestamp with time zone DEFAULT now() NOT NULL
);

--
-- Name: reward_prices; Type: TABLE; Schema: public; Owner: -
--

CREATE TABLE public.reward_prices (
    reward_key text NOT NULL,
    coins integer NOT NULL,
    CONSTRAINT reward_prices_coins_check CHECK ((coins > 0))
);

--
-- Name: routine_days; Type: TABLE; Schema: public; Owner: -
--

CREATE TABLE public.routine_days (
    id uuid DEFAULT gen_random_uuid() NOT NULL,
    user_id uuid NOT NULL,
    day_of_week integer NOT NULL,
    template_id uuid,
    is_rest boolean DEFAULT false,
    is_deload boolean DEFAULT false,
    notes text DEFAULT ''::text,
    created_at timestamp with time zone DEFAULT now() NOT NULL,
    updated_at timestamp with time zone DEFAULT now() NOT NULL,
    start_time time without time zone,
    CONSTRAINT routine_days_day_of_week_check CHECK (((day_of_week >= 0) AND (day_of_week <= 6)))
);

--
-- Name: scan_history; Type: TABLE; Schema: public; Owner: -
--

CREATE TABLE public.scan_history (
    id uuid DEFAULT gen_random_uuid() NOT NULL,
    user_id uuid NOT NULL,
    scanned_at timestamp with time zone DEFAULT now() NOT NULL,
    mode text DEFAULT 'food'::text NOT NULL,
    items jsonb DEFAULT '[]'::jsonb NOT NULL,
    image_preview text,
    created_at timestamp with time zone DEFAULT now() NOT NULL
);

--
-- Name: shop_prices; Type: TABLE; Schema: public; Owner: -
--

CREATE TABLE public.shop_prices (
    item_key text NOT NULL,
    price integer NOT NULL,
    CONSTRAINT shop_prices_price_check CHECK ((price > 0))
);

--
-- Name: sleep_logs; Type: TABLE; Schema: public; Owner: -
--

CREATE TABLE public.sleep_logs (
    id uuid DEFAULT gen_random_uuid() NOT NULL,
    user_id uuid NOT NULL,
    bedtime timestamp with time zone NOT NULL,
    waketime timestamp with time zone NOT NULL,
    quality integer DEFAULT 5,
    light_min integer DEFAULT 0,
    deep_min integer DEFAULT 0,
    rem_min integer DEFAULT 0,
    created_at timestamp with time zone DEFAULT now() NOT NULL,
    updated_at timestamp with time zone DEFAULT now() NOT NULL,
    caffeine_cutoff_time timestamp with time zone,
    screen_off_time timestamp with time zone,
    source text DEFAULT 'manual'::text NOT NULL,
    external_id text,
    asleep_min integer
);

--
-- Name: streak_freezes; Type: TABLE; Schema: public; Owner: -
--

CREATE TABLE public.streak_freezes (
    id uuid DEFAULT gen_random_uuid() NOT NULL,
    user_id uuid NOT NULL,
    acquired_at timestamp with time zone DEFAULT now() NOT NULL,
    used_on date
);

--
-- Name: supplement_intake_logs; Type: TABLE; Schema: public; Owner: -
--

CREATE TABLE public.supplement_intake_logs (
    id uuid DEFAULT gen_random_uuid() NOT NULL,
    user_id uuid NOT NULL,
    supplement_id uuid NOT NULL,
    date_time timestamp with time zone DEFAULT now() NOT NULL,
    taken boolean DEFAULT true,
    dose_override text DEFAULT ''::text,
    created_at timestamp with time zone DEFAULT now() NOT NULL
);

--
-- Name: supplements; Type: TABLE; Schema: public; Owner: -
--

CREATE TABLE public.supplements (
    id uuid DEFAULT gen_random_uuid() NOT NULL,
    user_id uuid NOT NULL,
    name text NOT NULL,
    category text DEFAULT 'other'::text,
    dose_text text DEFAULT ''::text,
    timing text DEFAULT 'morning'::text,
    cycle_mode text DEFAULT 'none'::text,
    cycle_on_weeks integer DEFAULT 0,
    cycle_off_weeks integer DEFAULT 0,
    notes text DEFAULT ''::text,
    created_at timestamp with time zone DEFAULT now() NOT NULL,
    updated_at timestamp with time zone DEFAULT now() NOT NULL,
    cycle_start_date date
);

--
-- Name: usda_food_cache; Type: TABLE; Schema: public; Owner: -
--

CREATE TABLE public.usda_food_cache (
    cache_key text NOT NULL,
    payload jsonb NOT NULL,
    expires_at timestamp with time zone NOT NULL,
    created_at timestamp with time zone DEFAULT now() NOT NULL,
    updated_at timestamp with time zone DEFAULT now() NOT NULL,
    CONSTRAINT usda_food_cache_cache_key_check CHECK (((char_length(cache_key) >= 16) AND (char_length(cache_key) <= 128)))
);

ALTER TABLE ONLY public.usda_food_cache FORCE ROW LEVEL SECURITY;

--
-- Name: water_logs; Type: TABLE; Schema: public; Owner: -
--

CREATE TABLE public.water_logs (
    id uuid DEFAULT gen_random_uuid() NOT NULL,
    user_id uuid NOT NULL,
    date date DEFAULT CURRENT_DATE NOT NULL,
    amount_ml integer DEFAULT 250 NOT NULL,
    logged_at timestamp with time zone DEFAULT now() NOT NULL,
    created_at timestamp with time zone DEFAULT now() NOT NULL
);

--
-- Name: wearable_sources; Type: TABLE; Schema: public; Owner: -
--

CREATE TABLE public.wearable_sources (
    id uuid DEFAULT gen_random_uuid() NOT NULL,
    user_id uuid NOT NULL,
    provider text NOT NULL,
    connected boolean DEFAULT false,
    last_sync timestamp with time zone,
    created_at timestamp with time zone DEFAULT now() NOT NULL,
    updated_at timestamp with time zone DEFAULT now() NOT NULL
);

--
-- Name: weekly_challenges; Type: TABLE; Schema: public; Owner: -
--

CREATE TABLE public.weekly_challenges (
    id uuid DEFAULT gen_random_uuid() NOT NULL,
    user_id uuid NOT NULL,
    week_start date NOT NULL,
    challenge_key text NOT NULL,
    title text NOT NULL,
    description text DEFAULT ''::text NOT NULL,
    icon text DEFAULT 'target'::text NOT NULL,
    target_value integer DEFAULT 1 NOT NULL,
    current_value integer DEFAULT 0 NOT NULL,
    completed boolean DEFAULT false NOT NULL,
    completed_at timestamp with time zone,
    reward_title text,
    reward_tier text DEFAULT 'bronze'::text NOT NULL,
    created_at timestamp with time zone DEFAULT now() NOT NULL,
    updated_at timestamp with time zone DEFAULT now() NOT NULL
);

--
-- Name: weekly_reviews; Type: TABLE; Schema: public; Owner: -
--

CREATE TABLE public.weekly_reviews (
    id uuid DEFAULT gen_random_uuid() NOT NULL,
    user_id uuid NOT NULL,
    week_start_date date NOT NULL,
    avg_kcal numeric DEFAULT 0,
    avg_protein_g numeric DEFAULT 0,
    workout_completion_pct numeric DEFAULT 0,
    avg_sleep_min numeric DEFAULT 0,
    readiness_avg numeric DEFAULT 0,
    insights jsonb DEFAULT '[]'::jsonb,
    recommendations jsonb DEFAULT '[]'::jsonb,
    created_at timestamp with time zone DEFAULT now() NOT NULL,
    updated_at timestamp with time zone DEFAULT now() NOT NULL
);

--
-- Name: weight_logs; Type: TABLE; Schema: public; Owner: -
--

CREATE TABLE public.weight_logs (
    id uuid DEFAULT gen_random_uuid() NOT NULL,
    user_id uuid NOT NULL,
    date date NOT NULL,
    weight_kg numeric NOT NULL,
    notes text DEFAULT ''::text,
    created_at timestamp with time zone DEFAULT now() NOT NULL
);

--
-- Name: workout_sessions; Type: TABLE; Schema: public; Owner: -
--

CREATE TABLE public.workout_sessions (
    id uuid DEFAULT gen_random_uuid() NOT NULL,
    user_id uuid NOT NULL,
    date_time timestamp with time zone DEFAULT now() NOT NULL,
    template_id uuid,
    template_name text DEFAULT ''::text,
    session_rpe integer DEFAULT 5,
    pain_flags jsonb DEFAULT '[]'::jsonb,
    sets jsonb DEFAULT '[]'::jsonb NOT NULL,
    volume_load numeric DEFAULT 0 NOT NULL,
    pr_detected boolean DEFAULT false,
    created_at timestamp with time zone DEFAULT now() NOT NULL,
    updated_at timestamp with time zone DEFAULT now() NOT NULL,
    source text DEFAULT 'manual'::text NOT NULL,
    external_id text,
    session_rpe_source text,
    duration_sec integer,
    started_at timestamp with time zone,
    skipped_exercises jsonb,
    CONSTRAINT workout_sessions_duration_sec_check CHECK (((duration_sec IS NULL) OR ((duration_sec > 0) AND (duration_sec <= 86400)))),
    CONSTRAINT workout_sessions_session_rpe_source_check CHECK (((session_rpe_source IS NULL) OR (session_rpe_source = ANY (ARRAY['actual'::text, 'self_reported'::text, 'planned'::text])))),
    CONSTRAINT workout_sessions_skipped_exercises_check CHECK (((skipped_exercises IS NULL) OR ((jsonb_typeof(skipped_exercises) = 'array'::text) AND (jsonb_array_length(skipped_exercises) <= 100)))),
    CONSTRAINT workout_sessions_started_at_check CHECK (((started_at IS NULL) OR (started_at <= date_time)))
);

--
-- Name: workout_templates; Type: TABLE; Schema: public; Owner: -
--

CREATE TABLE public.workout_templates (
    id uuid DEFAULT gen_random_uuid() NOT NULL,
    user_id uuid NOT NULL,
    name text NOT NULL,
    type text DEFAULT 'custom'::text,
    exercises jsonb DEFAULT '[]'::jsonb NOT NULL,
    created_at timestamp with time zone DEFAULT now() NOT NULL,
    updated_at timestamp with time zone DEFAULT now() NOT NULL
);

--
-- Name: ai_admin_refunds ai_admin_refunds_pkey; Type: CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.ai_admin_refunds
    ADD CONSTRAINT ai_admin_refunds_pkey PRIMARY KEY (reservation_id);

--
-- Name: ai_admin_usage_resets ai_admin_usage_resets_pkey; Type: CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.ai_admin_usage_resets
    ADD CONSTRAINT ai_admin_usage_resets_pkey PRIMARY KEY (id);

--
-- Name: ai_conversations ai_conversations_pkey; Type: CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.ai_conversations
    ADD CONSTRAINT ai_conversations_pkey PRIMARY KEY (id);

--
-- Name: ai_credit_ledger ai_credit_ledger_pkey; Type: CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.ai_credit_ledger
    ADD CONSTRAINT ai_credit_ledger_pkey PRIMARY KEY (id);

--
-- Name: ai_credit_ledger ai_credit_ledger_reservation_id_event_type_key; Type: CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.ai_credit_ledger
    ADD CONSTRAINT ai_credit_ledger_reservation_id_event_type_key UNIQUE (reservation_id, event_type);

--
-- Name: ai_credit_movements ai_credit_movements_pkey; Type: CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.ai_credit_movements
    ADD CONSTRAINT ai_credit_movements_pkey PRIMARY KEY (id);

--
-- Name: ai_credit_movements ai_credit_movements_user_id_idempotency_key_key; Type: CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.ai_credit_movements
    ADD CONSTRAINT ai_credit_movements_user_id_idempotency_key_key UNIQUE (user_id, idempotency_key);

--
-- Name: ai_credit_provider_attempts ai_credit_provider_attempts_pkey; Type: CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.ai_credit_provider_attempts
    ADD CONSTRAINT ai_credit_provider_attempts_pkey PRIMARY KEY (id);

--
-- Name: ai_credit_provider_attempts ai_credit_provider_attempts_reservation_id_attempt_number_key; Type: CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.ai_credit_provider_attempts
    ADD CONSTRAINT ai_credit_provider_attempts_reservation_id_attempt_number_key UNIQUE (reservation_id, attempt_number);

--
-- Name: ai_credit_reservations ai_credit_reservations_pkey; Type: CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.ai_credit_reservations
    ADD CONSTRAINT ai_credit_reservations_pkey PRIMARY KEY (id);

--
-- Name: ai_credit_reservations ai_credit_reservations_user_id_idempotency_key_key; Type: CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.ai_credit_reservations
    ADD CONSTRAINT ai_credit_reservations_user_id_idempotency_key_key UNIQUE (user_id, idempotency_key);

--
-- Name: ai_credits ai_credits_pkey; Type: CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.ai_credits
    ADD CONSTRAINT ai_credits_pkey PRIMARY KEY (user_id);

--
-- Name: ai_feature_switches ai_feature_switches_pkey; Type: CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.ai_feature_switches
    ADD CONSTRAINT ai_feature_switches_pkey PRIMARY KEY (kind);

--
-- Name: ai_messages ai_messages_pkey; Type: CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.ai_messages
    ADD CONSTRAINT ai_messages_pkey PRIMARY KEY (id);

--
-- Name: ai_operation_results ai_operation_results_pkey; Type: CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.ai_operation_results
    ADD CONSTRAINT ai_operation_results_pkey PRIMARY KEY (reservation_id);

--
-- Name: ai_usage ai_usage_pkey; Type: CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.ai_usage
    ADD CONSTRAINT ai_usage_pkey PRIMARY KEY (user_id, day, kind);

--
-- Name: app_feedback app_feedback_pkey; Type: CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.app_feedback
    ADD CONSTRAINT app_feedback_pkey PRIMARY KEY (id);

--
-- Name: app_roles app_roles_pkey; Type: CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.app_roles
    ADD CONSTRAINT app_roles_pkey PRIMARY KEY (user_id);

--
-- Name: awards awards_pkey; Type: CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.awards
    ADD CONSTRAINT awards_pkey PRIMARY KEY (id);

--
-- Name: awards awards_user_id_award_key_key; Type: CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.awards
    ADD CONSTRAINT awards_user_id_award_key_key UNIQUE (user_id, award_key);

--
-- Name: biometric_samples biometric_samples_pkey; Type: CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.biometric_samples
    ADD CONSTRAINT biometric_samples_pkey PRIMARY KEY (id);

--
-- Name: biometric_samples biometric_samples_user_external_key; Type: CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.biometric_samples
    ADD CONSTRAINT biometric_samples_user_external_key UNIQUE (user_id, external_id);

--
-- Name: body_checks body_checks_pkey; Type: CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.body_checks
    ADD CONSTRAINT body_checks_pkey PRIMARY KEY (id);

--
-- Name: body_measurements body_measurements_pkey; Type: CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.body_measurements
    ADD CONSTRAINT body_measurements_pkey PRIMARY KEY (id);

--
-- Name: body_measurements body_measurements_user_id_date_key; Type: CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.body_measurements
    ADD CONSTRAINT body_measurements_user_id_date_key UNIQUE (user_id, date);

--
-- Name: coach_memory coach_memory_pkey; Type: CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.coach_memory
    ADD CONSTRAINT coach_memory_pkey PRIMARY KEY (id);

--
-- Name: coach_memory coach_memory_user_id_fact_key; Type: CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.coach_memory
    ADD CONSTRAINT coach_memory_user_id_fact_key UNIQUE (user_id, fact);

--
-- Name: community_art community_art_path_key; Type: CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.community_art
    ADD CONSTRAINT community_art_path_key UNIQUE (path);

--
-- Name: community_art community_art_pkey; Type: CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.community_art
    ADD CONSTRAINT community_art_pkey PRIMARY KEY (id);

--
-- Name: community_blocks community_blocks_pkey; Type: CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.community_blocks
    ADD CONSTRAINT community_blocks_pkey PRIMARY KEY (blocker_id, blocked_id);

--
-- Name: community_challenge_members community_challenge_members_pkey; Type: CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.community_challenge_members
    ADD CONSTRAINT community_challenge_members_pkey PRIMARY KEY (challenge_id, user_id);

--
-- Name: community_challenges community_challenges_pkey; Type: CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.community_challenges
    ADD CONSTRAINT community_challenges_pkey PRIMARY KEY (id);

--
-- Name: community_comment_mentions community_comment_mentions_pkey; Type: CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.community_comment_mentions
    ADD CONSTRAINT community_comment_mentions_pkey PRIMARY KEY (comment_id, user_id);

--
-- Name: community_comments community_comments_pkey; Type: CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.community_comments
    ADD CONSTRAINT community_comments_pkey PRIMARY KEY (id);

--
-- Name: community_follows community_follows_pkey; Type: CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.community_follows
    ADD CONSTRAINT community_follows_pkey PRIMARY KEY (follower_id, followee_id);

--
-- Name: community_likes community_likes_pkey; Type: CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.community_likes
    ADD CONSTRAINT community_likes_pkey PRIMARY KEY (post_id, user_id);

--
-- Name: community_mutes community_mutes_pkey; Type: CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.community_mutes
    ADD CONSTRAINT community_mutes_pkey PRIMARY KEY (user_id, muted_id);

--
-- Name: community_notifications community_notifications_pkey; Type: CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.community_notifications
    ADD CONSTRAINT community_notifications_pkey PRIMARY KEY (id);

--
-- Name: community_post_hides community_post_hides_pkey; Type: CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.community_post_hides
    ADD CONSTRAINT community_post_hides_pkey PRIMARY KEY (user_id, post_id);

--
-- Name: community_post_tries community_post_tries_pkey; Type: CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.community_post_tries
    ADD CONSTRAINT community_post_tries_pkey PRIMARY KEY (post_id, user_id);

--
-- Name: community_posts community_posts_author_id_source_id_key; Type: CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.community_posts
    ADD CONSTRAINT community_posts_author_id_source_id_key UNIQUE (author_id, source_id);

--
-- Name: community_posts community_posts_pkey; Type: CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.community_posts
    ADD CONSTRAINT community_posts_pkey PRIMARY KEY (id);

--
-- Name: community_profiles community_profiles_handle_key; Type: CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.community_profiles
    ADD CONSTRAINT community_profiles_handle_key UNIQUE (handle);

--
-- Name: community_profiles community_profiles_pkey; Type: CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.community_profiles
    ADD CONSTRAINT community_profiles_pkey PRIMARY KEY (user_id);

--
-- Name: community_reports community_reports_pkey; Type: CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.community_reports
    ADD CONSTRAINT community_reports_pkey PRIMARY KEY (id);

--
-- Name: community_reports community_reports_reporter_id_comment_id_key; Type: CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.community_reports
    ADD CONSTRAINT community_reports_reporter_id_comment_id_key UNIQUE (reporter_id, comment_id);

--
-- Name: community_reports community_reports_reporter_id_post_id_key; Type: CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.community_reports
    ADD CONSTRAINT community_reports_reporter_id_post_id_key UNIQUE (reporter_id, post_id);

--
-- Name: community_restrictions community_restrictions_pkey; Type: CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.community_restrictions
    ADD CONSTRAINT community_restrictions_pkey PRIMARY KEY (user_id);

--
-- Name: community_review_requests community_review_requests_pkey; Type: CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.community_review_requests
    ADD CONSTRAINT community_review_requests_pkey PRIMARY KEY (id);

--
-- Name: community_saves community_saves_pkey; Type: CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.community_saves
    ADD CONSTRAINT community_saves_pkey PRIMARY KEY (post_id, user_id);

--
-- Name: community_settings community_settings_pkey; Type: CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.community_settings
    ADD CONSTRAINT community_settings_pkey PRIMARY KEY (user_id);

--
-- Name: daily_logs daily_logs_pkey; Type: CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.daily_logs
    ADD CONSTRAINT daily_logs_pkey PRIMARY KEY (id);

--
-- Name: daily_logs daily_logs_user_id_date_key; Type: CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.daily_logs
    ADD CONSTRAINT daily_logs_user_id_date_key UNIQUE (user_id, date);

--
-- Name: dm_messages dm_messages_pkey; Type: CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.dm_messages
    ADD CONSTRAINT dm_messages_pkey PRIMARY KEY (id);

--
-- Name: dm_threads dm_threads_pkey; Type: CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.dm_threads
    ADD CONSTRAINT dm_threads_pkey PRIMARY KEY (id);

--
-- Name: dm_threads dm_threads_user_a_user_b_key; Type: CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.dm_threads
    ADD CONSTRAINT dm_threads_user_a_user_b_key UNIQUE (user_a, user_b);

--
-- Name: edge_rate_limit_buckets edge_rate_limit_buckets_pkey; Type: CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.edge_rate_limit_buckets
    ADD CONSTRAINT edge_rate_limit_buckets_pkey PRIMARY KEY (bucket, window_start);

--
-- Name: entitlements entitlements_pkey; Type: CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.entitlements
    ADD CONSTRAINT entitlements_pkey PRIMARY KEY (user_id);

--
-- Name: exercise_favorites exercise_favorites_pkey; Type: CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.exercise_favorites
    ADD CONSTRAINT exercise_favorites_pkey PRIMARY KEY (user_id, exercise_id);

--
-- Name: exercise_guide_content exercise_guide_content_exercise_id_locale_key; Type: CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.exercise_guide_content
    ADD CONSTRAINT exercise_guide_content_exercise_id_locale_key UNIQUE (exercise_id, locale);

--
-- Name: exercise_guide_content exercise_guide_content_pkey; Type: CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.exercise_guide_content
    ADD CONSTRAINT exercise_guide_content_pkey PRIMARY KEY (id);

--
-- Name: exercise_media_content exercise_media_content_media_id_locale_key; Type: CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.exercise_media_content
    ADD CONSTRAINT exercise_media_content_media_id_locale_key UNIQUE (media_id, locale);

--
-- Name: exercise_media_content exercise_media_content_pkey; Type: CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.exercise_media_content
    ADD CONSTRAINT exercise_media_content_pkey PRIMARY KEY (id);

--
-- Name: exercise_media exercise_media_exercise_id_position_key; Type: CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.exercise_media
    ADD CONSTRAINT exercise_media_exercise_id_position_key UNIQUE (exercise_id, "position");

--
-- Name: exercise_media exercise_media_pkey; Type: CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.exercise_media
    ADD CONSTRAINT exercise_media_pkey PRIMARY KEY (id);

--
-- Name: exercises exercises_pkey; Type: CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.exercises
    ADD CONSTRAINT exercises_pkey PRIMARY KEY (id);

--
-- Name: food_items food_items_pkey; Type: CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.food_items
    ADD CONSTRAINT food_items_pkey PRIMARY KEY (id);

--
-- Name: grocery_items grocery_items_pkey; Type: CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.grocery_items
    ADD CONSTRAINT grocery_items_pkey PRIMARY KEY (id);

--
-- Name: habit_nudges habit_nudges_pkey; Type: CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.habit_nudges
    ADD CONSTRAINT habit_nudges_pkey PRIMARY KEY (id);

--
-- Name: koa_pause_log koa_pause_log_pkey; Type: CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.koa_pause_log
    ADD CONSTRAINT koa_pause_log_pkey PRIMARY KEY (user_id, starts_on);

--
-- Name: koa_pauses koa_pauses_pkey; Type: CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.koa_pauses
    ADD CONSTRAINT koa_pauses_pkey PRIMARY KEY (user_id);

--
-- Name: mascot_inventory mascot_inventory_pkey; Type: CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.mascot_inventory
    ADD CONSTRAINT mascot_inventory_pkey PRIMARY KEY (id);

--
-- Name: mascot_inventory mascot_inventory_user_id_item_key_key; Type: CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.mascot_inventory
    ADD CONSTRAINT mascot_inventory_user_id_item_key_key UNIQUE (user_id, item_key);

--
-- Name: mascot_transactions mascot_transactions_pkey; Type: CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.mascot_transactions
    ADD CONSTRAINT mascot_transactions_pkey PRIMARY KEY (id);

--
-- Name: mascot_transactions mascot_transactions_user_id_ref_key_key; Type: CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.mascot_transactions
    ADD CONSTRAINT mascot_transactions_user_id_ref_key_key UNIQUE (user_id, ref_key);

--
-- Name: meal_entries meal_entries_pkey; Type: CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.meal_entries
    ADD CONSTRAINT meal_entries_pkey PRIMARY KEY (id);

--
-- Name: meal_entry_items meal_entry_items_pkey; Type: CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.meal_entry_items
    ADD CONSTRAINT meal_entry_items_pkey PRIMARY KEY (id);

--
-- Name: meal_plan_items meal_plan_items_pkey; Type: CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.meal_plan_items
    ADD CONSTRAINT meal_plan_items_pkey PRIMARY KEY (id);

--
-- Name: meal_plans meal_plans_pkey; Type: CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.meal_plans
    ADD CONSTRAINT meal_plans_pkey PRIMARY KEY (id);

--
-- Name: moderation_audit_log moderation_audit_log_pkey; Type: CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.moderation_audit_log
    ADD CONSTRAINT moderation_audit_log_pkey PRIMARY KEY (id);

--
-- Name: plan_day_overrides plan_day_overrides_pkey; Type: CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.plan_day_overrides
    ADD CONSTRAINT plan_day_overrides_pkey PRIMARY KEY (user_id, date);

--
-- Name: profiles profiles_pkey; Type: CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.profiles
    ADD CONSTRAINT profiles_pkey PRIMARY KEY (id);

--
-- Name: profiles profiles_user_id_key; Type: CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.profiles
    ADD CONSTRAINT profiles_user_id_key UNIQUE (user_id);

--
-- Name: progress_photos progress_photos_pkey; Type: CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.progress_photos
    ADD CONSTRAINT progress_photos_pkey PRIMARY KEY (id);

--
-- Name: reward_prices reward_prices_pkey; Type: CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.reward_prices
    ADD CONSTRAINT reward_prices_pkey PRIMARY KEY (reward_key);

--
-- Name: routine_days routine_days_pkey; Type: CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.routine_days
    ADD CONSTRAINT routine_days_pkey PRIMARY KEY (id);

--
-- Name: scan_history scan_history_pkey; Type: CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.scan_history
    ADD CONSTRAINT scan_history_pkey PRIMARY KEY (id);

--
-- Name: shop_prices shop_prices_pkey; Type: CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.shop_prices
    ADD CONSTRAINT shop_prices_pkey PRIMARY KEY (item_key);

--
-- Name: sleep_logs sleep_logs_pkey; Type: CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.sleep_logs
    ADD CONSTRAINT sleep_logs_pkey PRIMARY KEY (id);

--
-- Name: sleep_logs sleep_logs_user_external_key; Type: CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.sleep_logs
    ADD CONSTRAINT sleep_logs_user_external_key UNIQUE (user_id, external_id);

--
-- Name: streak_freezes streak_freezes_pkey; Type: CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.streak_freezes
    ADD CONSTRAINT streak_freezes_pkey PRIMARY KEY (id);

--
-- Name: supplement_intake_logs supplement_intake_logs_pkey; Type: CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.supplement_intake_logs
    ADD CONSTRAINT supplement_intake_logs_pkey PRIMARY KEY (id);

--
-- Name: supplements supplements_pkey; Type: CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.supplements
    ADD CONSTRAINT supplements_pkey PRIMARY KEY (id);

--
-- Name: usda_food_cache usda_food_cache_pkey; Type: CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.usda_food_cache
    ADD CONSTRAINT usda_food_cache_pkey PRIMARY KEY (cache_key);

--
-- Name: water_logs water_logs_pkey; Type: CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.water_logs
    ADD CONSTRAINT water_logs_pkey PRIMARY KEY (id);

--
-- Name: wearable_sources wearable_sources_pkey; Type: CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.wearable_sources
    ADD CONSTRAINT wearable_sources_pkey PRIMARY KEY (id);

--
-- Name: wearable_sources wearable_sources_user_provider_unique; Type: CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.wearable_sources
    ADD CONSTRAINT wearable_sources_user_provider_unique UNIQUE (user_id, provider);

--
-- Name: weekly_challenges weekly_challenges_pkey; Type: CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.weekly_challenges
    ADD CONSTRAINT weekly_challenges_pkey PRIMARY KEY (id);

--
-- Name: weekly_challenges weekly_challenges_user_id_week_start_challenge_key_key; Type: CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.weekly_challenges
    ADD CONSTRAINT weekly_challenges_user_id_week_start_challenge_key_key UNIQUE (user_id, week_start, challenge_key);

--
-- Name: weekly_reviews weekly_reviews_pkey; Type: CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.weekly_reviews
    ADD CONSTRAINT weekly_reviews_pkey PRIMARY KEY (id);

--
-- Name: weekly_reviews weekly_reviews_user_id_week_start_date_key; Type: CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.weekly_reviews
    ADD CONSTRAINT weekly_reviews_user_id_week_start_date_key UNIQUE (user_id, week_start_date);

--
-- Name: weight_logs weight_logs_pkey; Type: CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.weight_logs
    ADD CONSTRAINT weight_logs_pkey PRIMARY KEY (id);

--
-- Name: weight_logs weight_logs_user_date_unique; Type: CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.weight_logs
    ADD CONSTRAINT weight_logs_user_date_unique UNIQUE (user_id, date);

--
-- Name: workout_sessions workout_sessions_pkey; Type: CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.workout_sessions
    ADD CONSTRAINT workout_sessions_pkey PRIMARY KEY (id);

--
-- Name: workout_sessions workout_sessions_user_external_key; Type: CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.workout_sessions
    ADD CONSTRAINT workout_sessions_user_external_key UNIQUE (user_id, external_id);

--
-- Name: workout_templates workout_templates_pkey; Type: CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.workout_templates
    ADD CONSTRAINT workout_templates_pkey PRIMARY KEY (id);

--
-- Name: ai_admin_refunds_actor_idx; Type: INDEX; Schema: public; Owner: -
--

CREATE INDEX ai_admin_refunds_actor_idx ON public.ai_admin_refunds USING btree (actor_id, created_at);

--
-- Name: ai_admin_refunds_movement_idx; Type: INDEX; Schema: public; Owner: -
--

CREATE INDEX ai_admin_refunds_movement_idx ON public.ai_admin_refunds USING btree (movement_id);

--
-- Name: ai_admin_refunds_user_idx; Type: INDEX; Schema: public; Owner: -
--

CREATE INDEX ai_admin_refunds_user_idx ON public.ai_admin_refunds USING btree (user_id);

--
-- Name: ai_admin_usage_resets_actor_idx; Type: INDEX; Schema: public; Owner: -
--

CREATE INDEX ai_admin_usage_resets_actor_idx ON public.ai_admin_usage_resets USING btree (actor_id, created_at, batch_id);

--
-- Name: ai_admin_usage_resets_user_idx; Type: INDEX; Schema: public; Owner: -
--

CREATE INDEX ai_admin_usage_resets_user_idx ON public.ai_admin_usage_resets USING btree (user_id, day);

--
-- Name: ai_credit_ledger_user_created_idx; Type: INDEX; Schema: public; Owner: -
--

CREATE INDEX ai_credit_ledger_user_created_idx ON public.ai_credit_ledger USING btree (user_id, created_at DESC);

--
-- Name: ai_credit_movements_one_opening_idx; Type: INDEX; Schema: public; Owner: -
--

CREATE UNIQUE INDEX ai_credit_movements_one_opening_idx ON public.ai_credit_movements USING btree (user_id) WHERE (movement_type = 'opening_balance'::text);

--
-- Name: ai_credit_movements_user_created_idx; Type: INDEX; Schema: public; Owner: -
--

CREATE INDEX ai_credit_movements_user_created_idx ON public.ai_credit_movements USING btree (user_id, created_at DESC);

--
-- Name: ai_credit_provider_attempts_request_idx; Type: INDEX; Schema: public; Owner: -
--

CREATE INDEX ai_credit_provider_attempts_request_idx ON public.ai_credit_provider_attempts USING btree (provider_request_id) WHERE (provider_request_id IS NOT NULL);

--
-- Name: ai_credit_provider_attempts_unknown_idx; Type: INDEX; Schema: public; Owner: -
--

CREATE INDEX ai_credit_provider_attempts_unknown_idx ON public.ai_credit_provider_attempts USING btree (dispatch_state, dispatched_at) WHERE (dispatch_state = ANY (ARRAY['dispatching'::text, 'accepted'::text, 'unknown'::text]));

--
-- Name: ai_credit_provider_attempts_user_created_idx; Type: INDEX; Schema: public; Owner: -
--

CREATE INDEX ai_credit_provider_attempts_user_created_idx ON public.ai_credit_provider_attempts USING btree (user_id, created_at DESC);

--
-- Name: ai_credit_reservations_anomaly_idx; Type: INDEX; Schema: public; Owner: -
--

CREATE INDEX ai_credit_reservations_anomaly_idx ON public.ai_credit_reservations USING btree (updated_at DESC) WHERE (anomaly OR (status = 'uncertain'::text));

--
-- Name: ai_credit_reservations_recovery_idx; Type: INDEX; Schema: public; Owner: -
--

CREATE INDEX ai_credit_reservations_recovery_idx ON public.ai_credit_reservations USING btree (status, expires_at) WHERE (status = ANY (ARRAY['reserved'::text, 'uncertain'::text]));

--
-- Name: ai_credit_reservations_user_created_idx; Type: INDEX; Schema: public; Owner: -
--

CREATE INDEX ai_credit_reservations_user_created_idx ON public.ai_credit_reservations USING btree (user_id, created_at DESC);

--
-- Name: ai_feature_switches_updated_by_idx; Type: INDEX; Schema: public; Owner: -
--

CREATE INDEX ai_feature_switches_updated_by_idx ON public.ai_feature_switches USING btree (updated_by);

--
-- Name: ai_operation_results_expires_idx; Type: INDEX; Schema: public; Owner: -
--

CREATE INDEX ai_operation_results_expires_idx ON public.ai_operation_results USING btree (expires_at);

--
-- Name: ai_operation_results_user_idx; Type: INDEX; Schema: public; Owner: -
--

CREATE INDEX ai_operation_results_user_idx ON public.ai_operation_results USING btree (user_id);

--
-- Name: app_feedback_status_created; Type: INDEX; Schema: public; Owner: -
--

CREATE INDEX app_feedback_status_created ON public.app_feedback USING btree (status, created_at DESC);

--
-- Name: app_feedback_user_created; Type: INDEX; Schema: public; Owner: -
--

CREATE INDEX app_feedback_user_created ON public.app_feedback USING btree (user_id, created_at DESC);

--
-- Name: body_checks_photo; Type: INDEX; Schema: public; Owner: -
--

CREATE UNIQUE INDEX body_checks_photo ON public.body_checks USING btree (photo_id);

--
-- Name: body_checks_user_date; Type: INDEX; Schema: public; Owner: -
--

CREATE INDEX body_checks_user_date ON public.body_checks USING btree (user_id, date DESC);

--
-- Name: community_art_pick_idx; Type: INDEX; Schema: public; Owner: -
--

CREATE INDEX community_art_pick_idx ON public.community_art USING btree (kind, active, style, sort);

--
-- Name: community_challenge_members_user_id_idx; Type: INDEX; Schema: public; Owner: -
--

CREATE INDEX community_challenge_members_user_id_idx ON public.community_challenge_members USING btree (user_id);

--
-- Name: community_comment_mentions_user_idx; Type: INDEX; Schema: public; Owner: -
--

CREATE INDEX community_comment_mentions_user_idx ON public.community_comment_mentions USING btree (user_id);

--
-- Name: community_comments_author_created_idx; Type: INDEX; Schema: public; Owner: -
--

CREATE INDEX community_comments_author_created_idx ON public.community_comments USING btree (author_id, created_at DESC);

--
-- Name: community_comments_parent_idx; Type: INDEX; Schema: public; Owner: -
--

CREATE INDEX community_comments_parent_idx ON public.community_comments USING btree (parent_id) WHERE (parent_id IS NOT NULL);

--
-- Name: community_comments_post_idx; Type: INDEX; Schema: public; Owner: -
--

CREATE INDEX community_comments_post_idx ON public.community_comments USING btree (post_id, created_at);

--
-- Name: community_follows_followee_idx; Type: INDEX; Schema: public; Owner: -
--

CREATE INDEX community_follows_followee_idx ON public.community_follows USING btree (followee_id);

--
-- Name: community_notifications_follow_once; Type: INDEX; Schema: public; Owner: -
--

CREATE UNIQUE INDEX community_notifications_follow_once ON public.community_notifications USING btree (user_id, actor_id) WHERE (kind = 'follow'::text);

--
-- Name: community_notifications_inbox; Type: INDEX; Schema: public; Owner: -
--

CREATE INDEX community_notifications_inbox ON public.community_notifications USING btree (user_id, created_at DESC);

--
-- Name: community_notifications_like_once; Type: INDEX; Schema: public; Owner: -
--

CREATE UNIQUE INDEX community_notifications_like_once ON public.community_notifications USING btree (user_id, actor_id, post_id) WHERE (kind = 'like'::text);

--
-- Name: community_notifications_milestone_once; Type: INDEX; Schema: public; Owner: -
--

CREATE UNIQUE INDEX community_notifications_milestone_once ON public.community_notifications USING btree (user_id, challenge_id, milestone) WHERE (kind = 'challenge_milestone'::text);

--
-- Name: community_notifications_one_per_comment; Type: INDEX; Schema: public; Owner: -
--

CREATE UNIQUE INDEX community_notifications_one_per_comment ON public.community_notifications USING btree (user_id, comment_id) WHERE (comment_id IS NOT NULL);

--
-- Name: community_notifications_save_once; Type: INDEX; Schema: public; Owner: -
--

CREATE UNIQUE INDEX community_notifications_save_once ON public.community_notifications USING btree (user_id, actor_id, post_id) WHERE (kind = 'save'::text);

--
-- Name: community_notifications_try_once; Type: INDEX; Schema: public; Owner: -
--

CREATE UNIQUE INDEX community_notifications_try_once ON public.community_notifications USING btree (user_id, actor_id, post_id) WHERE (kind = 'try'::text);

--
-- Name: community_posts_author_created_idx; Type: INDEX; Schema: public; Owner: -
--

CREATE INDEX community_posts_author_created_idx ON public.community_posts USING btree (author_id, created_at DESC);

--
-- Name: community_posts_feed_idx; Type: INDEX; Schema: public; Owner: -
--

CREATE INDEX community_posts_feed_idx ON public.community_posts USING btree (created_at DESC);

--
-- Name: community_posts_useful_idx; Type: INDEX; Schema: public; Owner: -
--

CREATE INDEX community_posts_useful_idx ON public.community_posts USING btree (created_at DESC, useful_score DESC);

--
-- Name: community_review_requests_one_live_per_comment; Type: INDEX; Schema: public; Owner: -
--

CREATE UNIQUE INDEX community_review_requests_one_live_per_comment ON public.community_review_requests USING btree (comment_id) WHERE (status = ANY (ARRAY['open'::text, 'upheld'::text]));

--
-- Name: community_review_requests_one_live_per_post; Type: INDEX; Schema: public; Owner: -
--

CREATE UNIQUE INDEX community_review_requests_one_live_per_post ON public.community_review_requests USING btree (post_id) WHERE (status = ANY (ARRAY['open'::text, 'upheld'::text]));

--
-- Name: community_saves_user_idx; Type: INDEX; Schema: public; Owner: -
--

CREATE INDEX community_saves_user_idx ON public.community_saves USING btree (user_id, created_at DESC);

--
-- Name: dm_messages_sender_idx; Type: INDEX; Schema: public; Owner: -
--

CREATE INDEX dm_messages_sender_idx ON public.dm_messages USING btree (sender_id, created_at DESC);

--
-- Name: dm_messages_thread_idx; Type: INDEX; Schema: public; Owner: -
--

CREATE INDEX dm_messages_thread_idx ON public.dm_messages USING btree (thread_id, created_at);

--
-- Name: dm_threads_a_idx; Type: INDEX; Schema: public; Owner: -
--

CREATE INDEX dm_threads_a_idx ON public.dm_threads USING btree (user_a, last_message_at DESC);

--
-- Name: dm_threads_b_idx; Type: INDEX; Schema: public; Owner: -
--

CREATE INDEX dm_threads_b_idx ON public.dm_threads USING btree (user_b, last_message_at DESC);

--
-- Name: exercise_favorites_exercise_id_idx; Type: INDEX; Schema: public; Owner: -
--

CREATE INDEX exercise_favorites_exercise_id_idx ON public.exercise_favorites USING btree (exercise_id);

--
-- Name: exercises_source_ref_key; Type: INDEX; Schema: public; Owner: -
--

CREATE UNIQUE INDEX exercises_source_ref_key ON public.exercises USING btree (source, source_ref) WHERE (source IS NOT NULL);

--
-- Name: food_items_source_ref_key; Type: INDEX; Schema: public; Owner: -
--

CREATE UNIQUE INDEX food_items_source_ref_key ON public.food_items USING btree (source, source_ref) WHERE (source IS NOT NULL);

--
-- Name: idx_ai_conversations_user_updated; Type: INDEX; Schema: public; Owner: -
--

CREATE INDEX idx_ai_conversations_user_updated ON public.ai_conversations USING btree (user_id, updated_at DESC);

--
-- Name: idx_ai_messages_conversation; Type: INDEX; Schema: public; Owner: -
--

CREATE INDEX idx_ai_messages_conversation ON public.ai_messages USING btree (conversation_id, created_at);

--
-- Name: idx_awards_user_earned; Type: INDEX; Schema: public; Owner: -
--

CREATE INDEX idx_awards_user_earned ON public.awards USING btree (user_id, earned_at DESC);

--
-- Name: idx_awards_user_type; Type: INDEX; Schema: public; Owner: -
--

CREATE INDEX idx_awards_user_type ON public.awards USING btree (user_id, award_type);

--
-- Name: idx_biometric_samples_user_datetime; Type: INDEX; Schema: public; Owner: -
--

CREATE INDEX idx_biometric_samples_user_datetime ON public.biometric_samples USING btree (user_id, date_time DESC);

--
-- Name: idx_coach_memory_user; Type: INDEX; Schema: public; Owner: -
--

CREATE INDEX idx_coach_memory_user ON public.coach_memory USING btree (user_id, last_confirmed DESC);

--
-- Name: idx_community_blocks_blocked_id; Type: INDEX; Schema: public; Owner: -
--

CREATE INDEX idx_community_blocks_blocked_id ON public.community_blocks USING btree (blocked_id);

--
-- Name: idx_community_likes_user_id; Type: INDEX; Schema: public; Owner: -
--

CREATE INDEX idx_community_likes_user_id ON public.community_likes USING btree (user_id);

--
-- Name: idx_community_mutes_muted_id; Type: INDEX; Schema: public; Owner: -
--

CREATE INDEX idx_community_mutes_muted_id ON public.community_mutes USING btree (muted_id);

--
-- Name: idx_community_notifications_actor_id; Type: INDEX; Schema: public; Owner: -
--

CREATE INDEX idx_community_notifications_actor_id ON public.community_notifications USING btree (actor_id);

--
-- Name: idx_community_notifications_challenge_id; Type: INDEX; Schema: public; Owner: -
--

CREATE INDEX idx_community_notifications_challenge_id ON public.community_notifications USING btree (challenge_id);

--
-- Name: idx_community_notifications_comment_id; Type: INDEX; Schema: public; Owner: -
--

CREATE INDEX idx_community_notifications_comment_id ON public.community_notifications USING btree (comment_id);

--
-- Name: idx_community_notifications_post_id; Type: INDEX; Schema: public; Owner: -
--

CREATE INDEX idx_community_notifications_post_id ON public.community_notifications USING btree (post_id);

--
-- Name: idx_community_post_hides_post_id; Type: INDEX; Schema: public; Owner: -
--

CREATE INDEX idx_community_post_hides_post_id ON public.community_post_hides USING btree (post_id);

--
-- Name: idx_community_post_tries_user_id; Type: INDEX; Schema: public; Owner: -
--

CREATE INDEX idx_community_post_tries_user_id ON public.community_post_tries USING btree (user_id);

--
-- Name: idx_community_posts_art_id; Type: INDEX; Schema: public; Owner: -
--

CREATE INDEX idx_community_posts_art_id ON public.community_posts USING btree (art_id);

--
-- Name: idx_community_reports_comment_id; Type: INDEX; Schema: public; Owner: -
--

CREATE INDEX idx_community_reports_comment_id ON public.community_reports USING btree (comment_id);

--
-- Name: idx_community_reports_post_id; Type: INDEX; Schema: public; Owner: -
--

CREATE INDEX idx_community_reports_post_id ON public.community_reports USING btree (post_id);

--
-- Name: idx_community_reports_reported_user_id; Type: INDEX; Schema: public; Owner: -
--

CREATE INDEX idx_community_reports_reported_user_id ON public.community_reports USING btree (reported_user_id);

--
-- Name: idx_community_review_requests_requester_id; Type: INDEX; Schema: public; Owner: -
--

CREATE INDEX idx_community_review_requests_requester_id ON public.community_review_requests USING btree (requester_id);

--
-- Name: idx_exercise_guide_content_exercise; Type: INDEX; Schema: public; Owner: -
--

CREATE INDEX idx_exercise_guide_content_exercise ON public.exercise_guide_content USING btree (exercise_id);

--
-- Name: idx_exercise_media_content_media; Type: INDEX; Schema: public; Owner: -
--

CREATE INDEX idx_exercise_media_content_media ON public.exercise_media_content USING btree (media_id);

--
-- Name: idx_exercises_user_id; Type: INDEX; Schema: public; Owner: -
--

CREATE INDEX idx_exercises_user_id ON public.exercises USING btree (user_id);

--
-- Name: idx_food_items_user; Type: INDEX; Schema: public; Owner: -
--

CREATE INDEX idx_food_items_user ON public.food_items USING btree (user_id);

--
-- Name: idx_grocery_items_user; Type: INDEX; Schema: public; Owner: -
--

CREATE INDEX idx_grocery_items_user ON public.grocery_items USING btree (user_id);

--
-- Name: idx_habit_nudges_user_id; Type: INDEX; Schema: public; Owner: -
--

CREATE INDEX idx_habit_nudges_user_id ON public.habit_nudges USING btree (user_id);

--
-- Name: idx_mascot_tx_user; Type: INDEX; Schema: public; Owner: -
--

CREATE INDEX idx_mascot_tx_user ON public.mascot_transactions USING btree (user_id, created_at DESC);

--
-- Name: idx_meal_entries_user_datetime; Type: INDEX; Schema: public; Owner: -
--

CREATE INDEX idx_meal_entries_user_datetime ON public.meal_entries USING btree (user_id, date_time DESC);

--
-- Name: idx_meal_entry_items_entry; Type: INDEX; Schema: public; Owner: -
--

CREATE INDEX idx_meal_entry_items_entry ON public.meal_entry_items USING btree (meal_entry_id);

--
-- Name: idx_meal_entry_items_food_item_id; Type: INDEX; Schema: public; Owner: -
--

CREATE INDEX idx_meal_entry_items_food_item_id ON public.meal_entry_items USING btree (food_item_id);

--
-- Name: idx_meal_plan_items_food_item_id; Type: INDEX; Schema: public; Owner: -
--

CREATE INDEX idx_meal_plan_items_food_item_id ON public.meal_plan_items USING btree (food_item_id);

--
-- Name: idx_meal_plan_items_plan; Type: INDEX; Schema: public; Owner: -
--

CREATE INDEX idx_meal_plan_items_plan ON public.meal_plan_items USING btree (meal_plan_id, day_index);

--
-- Name: idx_meal_plans_user_id; Type: INDEX; Schema: public; Owner: -
--

CREATE INDEX idx_meal_plans_user_id ON public.meal_plans USING btree (user_id);

--
-- Name: idx_plan_day_overrides_template_id; Type: INDEX; Schema: public; Owner: -
--

CREATE INDEX idx_plan_day_overrides_template_id ON public.plan_day_overrides USING btree (template_id);

--
-- Name: idx_progress_photos_user_date; Type: INDEX; Schema: public; Owner: -
--

CREATE INDEX idx_progress_photos_user_date ON public.progress_photos USING btree (user_id, date DESC);

--
-- Name: idx_routine_days_template_id; Type: INDEX; Schema: public; Owner: -
--

CREATE INDEX idx_routine_days_template_id ON public.routine_days USING btree (template_id);

--
-- Name: idx_routine_days_user_day; Type: INDEX; Schema: public; Owner: -
--

CREATE UNIQUE INDEX idx_routine_days_user_day ON public.routine_days USING btree (user_id, day_of_week);

--
-- Name: idx_scan_history_user; Type: INDEX; Schema: public; Owner: -
--

CREATE INDEX idx_scan_history_user ON public.scan_history USING btree (user_id, scanned_at DESC);

--
-- Name: idx_sleep_logs_user_bedtime; Type: INDEX; Schema: public; Owner: -
--

CREATE INDEX idx_sleep_logs_user_bedtime ON public.sleep_logs USING btree (user_id, bedtime DESC);

--
-- Name: idx_supplement_intake_logs_supplement_id; Type: INDEX; Schema: public; Owner: -
--

CREATE INDEX idx_supplement_intake_logs_supplement_id ON public.supplement_intake_logs USING btree (supplement_id);

--
-- Name: idx_supplement_intake_user_datetime; Type: INDEX; Schema: public; Owner: -
--

CREATE INDEX idx_supplement_intake_user_datetime ON public.supplement_intake_logs USING btree (user_id, date_time DESC);

--
-- Name: idx_supplements_user_id; Type: INDEX; Schema: public; Owner: -
--

CREATE INDEX idx_supplements_user_id ON public.supplements USING btree (user_id);

--
-- Name: idx_water_logs_user_date; Type: INDEX; Schema: public; Owner: -
--

CREATE INDEX idx_water_logs_user_date ON public.water_logs USING btree (user_id, date);

--
-- Name: idx_weekly_challenges_user_week; Type: INDEX; Schema: public; Owner: -
--

CREATE INDEX idx_weekly_challenges_user_week ON public.weekly_challenges USING btree (user_id, week_start DESC);

--
-- Name: idx_workout_sessions_template_id; Type: INDEX; Schema: public; Owner: -
--

CREATE INDEX idx_workout_sessions_template_id ON public.workout_sessions USING btree (template_id);

--
-- Name: idx_workout_sessions_user_datetime; Type: INDEX; Schema: public; Owner: -
--

CREATE INDEX idx_workout_sessions_user_datetime ON public.workout_sessions USING btree (user_id, date_time DESC);

--
-- Name: idx_workout_templates_user_id; Type: INDEX; Schema: public; Owner: -
--

CREATE INDEX idx_workout_templates_user_id ON public.workout_templates USING btree (user_id);

--
-- Name: moderation_audit_log_recent; Type: INDEX; Schema: public; Owner: -
--

CREATE INDEX moderation_audit_log_recent ON public.moderation_audit_log USING btree (created_at DESC);

--
-- Name: moderation_audit_log_target; Type: INDEX; Schema: public; Owner: -
--

CREATE INDEX moderation_audit_log_target ON public.moderation_audit_log USING btree (target_type, target_id, created_at DESC);

--
-- Name: streak_freezes_one_per_day; Type: INDEX; Schema: public; Owner: -
--

CREATE UNIQUE INDEX streak_freezes_one_per_day ON public.streak_freezes USING btree (user_id, used_on) WHERE (used_on IS NOT NULL);

--
-- Name: streak_freezes_unused; Type: INDEX; Schema: public; Owner: -
--

CREATE INDEX streak_freezes_unused ON public.streak_freezes USING btree (user_id) WHERE (used_on IS NULL);

--
-- Name: usda_food_cache_expires_idx; Type: INDEX; Schema: public; Owner: -
--

CREATE INDEX usda_food_cache_expires_idx ON public.usda_food_cache USING btree (expires_at);

--
-- Name: app_feedback app_feedback_rate_limit; Type: TRIGGER; Schema: public; Owner: -
--

CREATE TRIGGER app_feedback_rate_limit BEFORE INSERT ON public.app_feedback FOR EACH ROW EXECUTE FUNCTION public.app_feedback_rate_limit();

--
-- Name: coach_memory coach_memory_trim; Type: TRIGGER; Schema: public; Owner: -
--

CREATE TRIGGER coach_memory_trim AFTER INSERT ON public.coach_memory FOR EACH ROW EXECUTE FUNCTION public.trim_coach_memory();

--
-- Name: community_blocks community_blocks_unfollow; Type: TRIGGER; Schema: public; Owner: -
--

CREATE TRIGGER community_blocks_unfollow AFTER INSERT ON public.community_blocks FOR EACH ROW EXECUTE FUNCTION public.community_blocks_unfollow();

--
-- Name: community_comments community_comments_count; Type: TRIGGER; Schema: public; Owner: -
--

CREATE TRIGGER community_comments_count AFTER INSERT OR DELETE OR UPDATE OF hidden ON public.community_comments FOR EACH ROW EXECUTE FUNCTION public.community_comment_count_bump();

--
-- Name: community_comments community_comments_hidden_unnotify; Type: TRIGGER; Schema: public; Owner: -
--

CREATE TRIGGER community_comments_hidden_unnotify AFTER UPDATE OF hidden ON public.community_comments FOR EACH ROW WHEN ((new.hidden AND (NOT old.hidden))) EXECUTE FUNCTION public.community_unnotify();

--
-- Name: community_comments community_comments_notify; Type: TRIGGER; Schema: public; Owner: -
--

CREATE TRIGGER community_comments_notify AFTER INSERT ON public.community_comments FOR EACH ROW EXECUTE FUNCTION public.community_notify();

--
-- Name: community_comments community_comments_notify_thread; Type: TRIGGER; Schema: public; Owner: -
--

CREATE TRIGGER community_comments_notify_thread AFTER INSERT ON public.community_comments FOR EACH ROW EXECUTE FUNCTION public.community_notify_thread();

--
-- Name: community_comments community_comments_posting_guard; Type: TRIGGER; Schema: public; Owner: -
--

CREATE TRIGGER community_comments_posting_guard BEFORE INSERT ON public.community_comments FOR EACH ROW EXECUTE FUNCTION public.community_posting_guard();

--
-- Name: community_comments community_comments_thread; Type: TRIGGER; Schema: public; Owner: -
--

CREATE TRIGGER community_comments_thread BEFORE INSERT OR UPDATE OF parent_id ON public.community_comments FOR EACH ROW EXECUTE FUNCTION public.community_comment_thread();

--
-- Name: community_comments community_comments_useful; Type: TRIGGER; Schema: public; Owner: -
--

CREATE TRIGGER community_comments_useful AFTER INSERT OR DELETE ON public.community_comments FOR EACH ROW EXECUTE FUNCTION public.community_useful_bump();

--
-- Name: community_follows community_follows_notify; Type: TRIGGER; Schema: public; Owner: -
--

CREATE TRIGGER community_follows_notify AFTER INSERT ON public.community_follows FOR EACH ROW EXECUTE FUNCTION public.community_notify();

--
-- Name: community_follows community_follows_unnotify; Type: TRIGGER; Schema: public; Owner: -
--

CREATE TRIGGER community_follows_unnotify AFTER DELETE ON public.community_follows FOR EACH ROW EXECUTE FUNCTION public.community_unnotify();

--
-- Name: community_likes community_likes_count; Type: TRIGGER; Schema: public; Owner: -
--

CREATE TRIGGER community_likes_count AFTER INSERT OR DELETE ON public.community_likes FOR EACH ROW EXECUTE FUNCTION public.community_count_bump();

--
-- Name: community_likes community_likes_notify; Type: TRIGGER; Schema: public; Owner: -
--

CREATE TRIGGER community_likes_notify AFTER INSERT ON public.community_likes FOR EACH ROW EXECUTE FUNCTION public.community_notify();

--
-- Name: community_likes community_likes_unnotify; Type: TRIGGER; Schema: public; Owner: -
--

CREATE TRIGGER community_likes_unnotify AFTER DELETE ON public.community_likes FOR EACH ROW EXECUTE FUNCTION public.community_unnotify();

--
-- Name: community_likes community_likes_useful; Type: TRIGGER; Schema: public; Owner: -
--

CREATE TRIGGER community_likes_useful AFTER INSERT OR DELETE ON public.community_likes FOR EACH ROW EXECUTE FUNCTION public.community_useful_bump();

--
-- Name: community_notifications community_notifications_filter; Type: TRIGGER; Schema: public; Owner: -
--

CREATE TRIGGER community_notifications_filter BEFORE INSERT ON public.community_notifications FOR EACH ROW EXECUTE FUNCTION public.community_notify_filter();

--
-- Name: community_post_tries community_post_tries_count; Type: TRIGGER; Schema: public; Owner: -
--

CREATE TRIGGER community_post_tries_count AFTER INSERT OR DELETE ON public.community_post_tries FOR EACH ROW EXECUTE FUNCTION public.community_try_count_bump();

--
-- Name: community_post_tries community_post_tries_notify; Type: TRIGGER; Schema: public; Owner: -
--

CREATE TRIGGER community_post_tries_notify AFTER INSERT ON public.community_post_tries FOR EACH ROW EXECUTE FUNCTION public.community_notify_more();

--
-- Name: community_post_tries community_post_tries_useful; Type: TRIGGER; Schema: public; Owner: -
--

CREATE TRIGGER community_post_tries_useful AFTER INSERT OR DELETE ON public.community_post_tries FOR EACH ROW EXECUTE FUNCTION public.community_useful_bump();

--
-- Name: community_posts community_posts_art_check; Type: TRIGGER; Schema: public; Owner: -
--

CREATE TRIGGER community_posts_art_check BEFORE INSERT OR UPDATE OF art_id, kind ON public.community_posts FOR EACH ROW EXECUTE FUNCTION public.community_posts_art_check();

--
-- Name: community_posts community_posts_posting_guard; Type: TRIGGER; Schema: public; Owner: -
--

CREATE TRIGGER community_posts_posting_guard BEFORE INSERT ON public.community_posts FOR EACH ROW EXECUTE FUNCTION public.community_posting_guard();

--
-- Name: community_profiles community_profiles_guard; Type: TRIGGER; Schema: public; Owner: -
--

CREATE TRIGGER community_profiles_guard BEFORE INSERT OR UPDATE ON public.community_profiles FOR EACH ROW EXECUTE FUNCTION public.community_profiles_guard();

--
-- Name: community_reports community_reports_autohide; Type: TRIGGER; Schema: public; Owner: -
--

CREATE TRIGGER community_reports_autohide AFTER INSERT ON public.community_reports FOR EACH ROW EXECUTE FUNCTION public.community_reports_autohide();

--
-- Name: community_reports community_reports_guard; Type: TRIGGER; Schema: public; Owner: -
--

CREATE TRIGGER community_reports_guard BEFORE INSERT ON public.community_reports FOR EACH ROW EXECUTE FUNCTION public.community_reports_guard();

--
-- Name: community_reports community_reports_hide_for_reporter; Type: TRIGGER; Schema: public; Owner: -
--

CREATE TRIGGER community_reports_hide_for_reporter AFTER INSERT ON public.community_reports FOR EACH ROW EXECUTE FUNCTION public.community_reports_hide_for_reporter();

--
-- Name: community_saves community_saves_count; Type: TRIGGER; Schema: public; Owner: -
--

CREATE TRIGGER community_saves_count AFTER INSERT OR DELETE ON public.community_saves FOR EACH ROW EXECUTE FUNCTION public.community_count_bump();

--
-- Name: community_saves community_saves_notify; Type: TRIGGER; Schema: public; Owner: -
--

CREATE TRIGGER community_saves_notify AFTER INSERT ON public.community_saves FOR EACH ROW EXECUTE FUNCTION public.community_notify_more();

--
-- Name: community_saves community_saves_unnotify; Type: TRIGGER; Schema: public; Owner: -
--

CREATE TRIGGER community_saves_unnotify AFTER DELETE ON public.community_saves FOR EACH ROW EXECUTE FUNCTION public.community_notify_more();

--
-- Name: community_saves community_saves_useful; Type: TRIGGER; Schema: public; Owner: -
--

CREATE TRIGGER community_saves_useful AFTER INSERT OR DELETE ON public.community_saves FOR EACH ROW EXECUTE FUNCTION public.community_useful_bump();

--
-- Name: dm_messages dm_messages_workout_guard; Type: TRIGGER; Schema: public; Owner: -
--

CREATE TRIGGER dm_messages_workout_guard BEFORE INSERT OR UPDATE OF workout ON public.dm_messages FOR EACH ROW EXECUTE FUNCTION public.dm_messages_workout_guard();

--
-- Name: dm_threads dm_threads_last_text_cap; Type: TRIGGER; Schema: public; Owner: -
--

CREATE TRIGGER dm_threads_last_text_cap BEFORE INSERT OR UPDATE OF last_text ON public.dm_threads FOR EACH ROW EXECUTE FUNCTION public.dm_threads_last_text_cap();

--
-- Name: mascot_inventory mascot_inventory_no_swap; Type: TRIGGER; Schema: public; Owner: -
--

CREATE TRIGGER mascot_inventory_no_swap BEFORE UPDATE ON public.mascot_inventory FOR EACH ROW EXECUTE FUNCTION public.mascot_inventory_item_is_fixed();

--
-- Name: mascot_transactions mascot_transactions_reason_cap; Type: TRIGGER; Schema: public; Owner: -
--

CREATE TRIGGER mascot_transactions_reason_cap BEFORE INSERT OR UPDATE OF reason ON public.mascot_transactions FOR EACH ROW EXECUTE FUNCTION public.mascot_transactions_reason_cap();

--
-- Name: moderation_audit_log moderation_audit_no_truncate; Type: TRIGGER; Schema: public; Owner: -
--

CREATE TRIGGER moderation_audit_no_truncate BEFORE TRUNCATE ON public.moderation_audit_log FOR EACH STATEMENT EXECUTE FUNCTION public.moderation_audit_immutable();

--
-- Name: moderation_audit_log moderation_audit_no_update_delete; Type: TRIGGER; Schema: public; Owner: -
--

CREATE TRIGGER moderation_audit_no_update_delete BEFORE DELETE OR UPDATE ON public.moderation_audit_log FOR EACH ROW EXECUTE FUNCTION public.moderation_audit_immutable();

--
-- Name: ai_conversations update_ai_conversations_updated_at; Type: TRIGGER; Schema: public; Owner: -
--

CREATE TRIGGER update_ai_conversations_updated_at BEFORE UPDATE ON public.ai_conversations FOR EACH ROW EXECUTE FUNCTION public.update_updated_at_column();

--
-- Name: body_measurements update_body_measurements_updated_at; Type: TRIGGER; Schema: public; Owner: -
--

CREATE TRIGGER update_body_measurements_updated_at BEFORE UPDATE ON public.body_measurements FOR EACH ROW EXECUTE FUNCTION public.update_updated_at_column();

--
-- Name: daily_logs update_daily_logs_updated_at; Type: TRIGGER; Schema: public; Owner: -
--

CREATE TRIGGER update_daily_logs_updated_at BEFORE UPDATE ON public.daily_logs FOR EACH ROW EXECUTE FUNCTION public.update_updated_at_column();

--
-- Name: food_items update_food_items_updated_at; Type: TRIGGER; Schema: public; Owner: -
--

CREATE TRIGGER update_food_items_updated_at BEFORE UPDATE ON public.food_items FOR EACH ROW EXECUTE FUNCTION public.update_updated_at_column();

--
-- Name: grocery_items update_grocery_items_updated_at; Type: TRIGGER; Schema: public; Owner: -
--

CREATE TRIGGER update_grocery_items_updated_at BEFORE UPDATE ON public.grocery_items FOR EACH ROW EXECUTE FUNCTION public.update_updated_at_column();

--
-- Name: habit_nudges update_habit_nudges_updated_at; Type: TRIGGER; Schema: public; Owner: -
--

CREATE TRIGGER update_habit_nudges_updated_at BEFORE UPDATE ON public.habit_nudges FOR EACH ROW EXECUTE FUNCTION public.update_updated_at_column();

--
-- Name: meal_entries update_meal_entries_updated_at; Type: TRIGGER; Schema: public; Owner: -
--

CREATE TRIGGER update_meal_entries_updated_at BEFORE UPDATE ON public.meal_entries FOR EACH ROW EXECUTE FUNCTION public.update_updated_at_column();

--
-- Name: meal_plans update_meal_plans_updated_at; Type: TRIGGER; Schema: public; Owner: -
--

CREATE TRIGGER update_meal_plans_updated_at BEFORE UPDATE ON public.meal_plans FOR EACH ROW EXECUTE FUNCTION public.update_updated_at_column();

--
-- Name: plan_day_overrides update_plan_day_overrides_updated_at; Type: TRIGGER; Schema: public; Owner: -
--

CREATE TRIGGER update_plan_day_overrides_updated_at BEFORE UPDATE ON public.plan_day_overrides FOR EACH ROW EXECUTE FUNCTION public.update_updated_at_column();

--
-- Name: profiles update_profiles_updated_at; Type: TRIGGER; Schema: public; Owner: -
--

CREATE TRIGGER update_profiles_updated_at BEFORE UPDATE ON public.profiles FOR EACH ROW EXECUTE FUNCTION public.update_updated_at_column();

--
-- Name: routine_days update_routine_days_updated_at; Type: TRIGGER; Schema: public; Owner: -
--

CREATE TRIGGER update_routine_days_updated_at BEFORE UPDATE ON public.routine_days FOR EACH ROW EXECUTE FUNCTION public.update_updated_at_column();

--
-- Name: sleep_logs update_sleep_logs_updated_at; Type: TRIGGER; Schema: public; Owner: -
--

CREATE TRIGGER update_sleep_logs_updated_at BEFORE UPDATE ON public.sleep_logs FOR EACH ROW EXECUTE FUNCTION public.update_updated_at_column();

--
-- Name: supplements update_supplements_updated_at; Type: TRIGGER; Schema: public; Owner: -
--

CREATE TRIGGER update_supplements_updated_at BEFORE UPDATE ON public.supplements FOR EACH ROW EXECUTE FUNCTION public.update_updated_at_column();

--
-- Name: wearable_sources update_wearable_sources_updated_at; Type: TRIGGER; Schema: public; Owner: -
--

CREATE TRIGGER update_wearable_sources_updated_at BEFORE UPDATE ON public.wearable_sources FOR EACH ROW EXECUTE FUNCTION public.update_updated_at_column();

--
-- Name: weekly_challenges update_weekly_challenges_updated_at; Type: TRIGGER; Schema: public; Owner: -
--

CREATE TRIGGER update_weekly_challenges_updated_at BEFORE UPDATE ON public.weekly_challenges FOR EACH ROW EXECUTE FUNCTION public.update_updated_at_column();

--
-- Name: weekly_reviews update_weekly_reviews_updated_at; Type: TRIGGER; Schema: public; Owner: -
--

CREATE TRIGGER update_weekly_reviews_updated_at BEFORE UPDATE ON public.weekly_reviews FOR EACH ROW EXECUTE FUNCTION public.update_updated_at_column();

--
-- Name: workout_sessions update_workout_sessions_updated_at; Type: TRIGGER; Schema: public; Owner: -
--

CREATE TRIGGER update_workout_sessions_updated_at BEFORE UPDATE ON public.workout_sessions FOR EACH ROW EXECUTE FUNCTION public.update_updated_at_column();

--
-- Name: workout_templates update_workout_templates_updated_at; Type: TRIGGER; Schema: public; Owner: -
--

CREATE TRIGGER update_workout_templates_updated_at BEFORE UPDATE ON public.workout_templates FOR EACH ROW EXECUTE FUNCTION public.update_updated_at_column();

--
-- Name: workout_sessions workout_sessions_challenge_milestone; Type: TRIGGER; Schema: public; Owner: -
--

CREATE TRIGGER workout_sessions_challenge_milestone AFTER INSERT ON public.workout_sessions FOR EACH ROW EXECUTE FUNCTION public.community_notify_milestone();

--
-- Name: ai_admin_refunds ai_admin_refunds_actor_id_fkey; Type: FK CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.ai_admin_refunds
    ADD CONSTRAINT ai_admin_refunds_actor_id_fkey FOREIGN KEY (actor_id) REFERENCES auth.users(id) ON DELETE SET NULL;

--
-- Name: ai_admin_refunds ai_admin_refunds_movement_id_fkey; Type: FK CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.ai_admin_refunds
    ADD CONSTRAINT ai_admin_refunds_movement_id_fkey FOREIGN KEY (movement_id) REFERENCES public.ai_credit_movements(id) ON DELETE SET NULL;

--
-- Name: ai_admin_refunds ai_admin_refunds_reservation_id_fkey; Type: FK CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.ai_admin_refunds
    ADD CONSTRAINT ai_admin_refunds_reservation_id_fkey FOREIGN KEY (reservation_id) REFERENCES public.ai_credit_reservations(id) ON DELETE CASCADE;

--
-- Name: ai_admin_refunds ai_admin_refunds_user_id_fkey; Type: FK CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.ai_admin_refunds
    ADD CONSTRAINT ai_admin_refunds_user_id_fkey FOREIGN KEY (user_id) REFERENCES auth.users(id) ON DELETE CASCADE;

--
-- Name: ai_admin_usage_resets ai_admin_usage_resets_actor_id_fkey; Type: FK CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.ai_admin_usage_resets
    ADD CONSTRAINT ai_admin_usage_resets_actor_id_fkey FOREIGN KEY (actor_id) REFERENCES auth.users(id) ON DELETE SET NULL;

--
-- Name: ai_admin_usage_resets ai_admin_usage_resets_user_id_fkey; Type: FK CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.ai_admin_usage_resets
    ADD CONSTRAINT ai_admin_usage_resets_user_id_fkey FOREIGN KEY (user_id) REFERENCES auth.users(id) ON DELETE CASCADE;

--
-- Name: ai_conversations ai_conversations_user_id_fkey; Type: FK CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.ai_conversations
    ADD CONSTRAINT ai_conversations_user_id_fkey FOREIGN KEY (user_id) REFERENCES auth.users(id) ON DELETE CASCADE;

--
-- Name: ai_credit_ledger ai_credit_ledger_reservation_id_fkey; Type: FK CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.ai_credit_ledger
    ADD CONSTRAINT ai_credit_ledger_reservation_id_fkey FOREIGN KEY (reservation_id) REFERENCES public.ai_credit_reservations(id) ON DELETE CASCADE;

--
-- Name: ai_credit_ledger ai_credit_ledger_user_id_fkey; Type: FK CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.ai_credit_ledger
    ADD CONSTRAINT ai_credit_ledger_user_id_fkey FOREIGN KEY (user_id) REFERENCES auth.users(id) ON DELETE CASCADE;

--
-- Name: ai_credit_movements ai_credit_movements_user_id_fkey; Type: FK CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.ai_credit_movements
    ADD CONSTRAINT ai_credit_movements_user_id_fkey FOREIGN KEY (user_id) REFERENCES auth.users(id) ON DELETE CASCADE;

--
-- Name: ai_credit_provider_attempts ai_credit_provider_attempts_reservation_id_fkey; Type: FK CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.ai_credit_provider_attempts
    ADD CONSTRAINT ai_credit_provider_attempts_reservation_id_fkey FOREIGN KEY (reservation_id) REFERENCES public.ai_credit_reservations(id) ON DELETE CASCADE;

--
-- Name: ai_credit_provider_attempts ai_credit_provider_attempts_user_id_fkey; Type: FK CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.ai_credit_provider_attempts
    ADD CONSTRAINT ai_credit_provider_attempts_user_id_fkey FOREIGN KEY (user_id) REFERENCES auth.users(id) ON DELETE CASCADE;

--
-- Name: ai_credit_reservations ai_credit_reservations_user_id_fkey; Type: FK CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.ai_credit_reservations
    ADD CONSTRAINT ai_credit_reservations_user_id_fkey FOREIGN KEY (user_id) REFERENCES auth.users(id) ON DELETE CASCADE;

--
-- Name: ai_credits ai_credits_user_id_fkey; Type: FK CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.ai_credits
    ADD CONSTRAINT ai_credits_user_id_fkey FOREIGN KEY (user_id) REFERENCES auth.users(id) ON DELETE CASCADE;

--
-- Name: ai_feature_switches ai_feature_switches_updated_by_fkey; Type: FK CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.ai_feature_switches
    ADD CONSTRAINT ai_feature_switches_updated_by_fkey FOREIGN KEY (updated_by) REFERENCES auth.users(id) ON DELETE SET NULL;

--
-- Name: ai_messages ai_messages_conversation_id_fkey; Type: FK CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.ai_messages
    ADD CONSTRAINT ai_messages_conversation_id_fkey FOREIGN KEY (conversation_id) REFERENCES public.ai_conversations(id) ON DELETE CASCADE;

--
-- Name: ai_operation_results ai_operation_results_reservation_id_fkey; Type: FK CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.ai_operation_results
    ADD CONSTRAINT ai_operation_results_reservation_id_fkey FOREIGN KEY (reservation_id) REFERENCES public.ai_credit_reservations(id) ON DELETE CASCADE;

--
-- Name: ai_operation_results ai_operation_results_user_id_fkey; Type: FK CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.ai_operation_results
    ADD CONSTRAINT ai_operation_results_user_id_fkey FOREIGN KEY (user_id) REFERENCES auth.users(id) ON DELETE CASCADE;

--
-- Name: ai_usage ai_usage_user_id_fkey; Type: FK CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.ai_usage
    ADD CONSTRAINT ai_usage_user_id_fkey FOREIGN KEY (user_id) REFERENCES auth.users(id) ON DELETE CASCADE;

--
-- Name: app_feedback app_feedback_user_id_fkey; Type: FK CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.app_feedback
    ADD CONSTRAINT app_feedback_user_id_fkey FOREIGN KEY (user_id) REFERENCES auth.users(id) ON DELETE CASCADE;

--
-- Name: app_roles app_roles_user_id_fkey; Type: FK CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.app_roles
    ADD CONSTRAINT app_roles_user_id_fkey FOREIGN KEY (user_id) REFERENCES auth.users(id) ON DELETE CASCADE;

--
-- Name: awards awards_user_id_fkey; Type: FK CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.awards
    ADD CONSTRAINT awards_user_id_fkey FOREIGN KEY (user_id) REFERENCES auth.users(id) ON DELETE CASCADE;

--
-- Name: biometric_samples biometric_samples_user_id_fkey; Type: FK CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.biometric_samples
    ADD CONSTRAINT biometric_samples_user_id_fkey FOREIGN KEY (user_id) REFERENCES auth.users(id) ON DELETE CASCADE;

--
-- Name: body_checks body_checks_photo_id_fkey; Type: FK CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.body_checks
    ADD CONSTRAINT body_checks_photo_id_fkey FOREIGN KEY (photo_id) REFERENCES public.progress_photos(id) ON DELETE CASCADE;

--
-- Name: body_checks body_checks_user_id_fkey; Type: FK CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.body_checks
    ADD CONSTRAINT body_checks_user_id_fkey FOREIGN KEY (user_id) REFERENCES auth.users(id) ON DELETE CASCADE;

--
-- Name: body_measurements body_measurements_user_id_fkey; Type: FK CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.body_measurements
    ADD CONSTRAINT body_measurements_user_id_fkey FOREIGN KEY (user_id) REFERENCES auth.users(id) ON DELETE CASCADE;

--
-- Name: coach_memory coach_memory_user_id_fkey; Type: FK CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.coach_memory
    ADD CONSTRAINT coach_memory_user_id_fkey FOREIGN KEY (user_id) REFERENCES auth.users(id) ON DELETE CASCADE;

--
-- Name: community_blocks community_blocks_blocked_id_fkey; Type: FK CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.community_blocks
    ADD CONSTRAINT community_blocks_blocked_id_fkey FOREIGN KEY (blocked_id) REFERENCES auth.users(id) ON DELETE CASCADE;

--
-- Name: community_blocks community_blocks_blocker_id_fkey; Type: FK CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.community_blocks
    ADD CONSTRAINT community_blocks_blocker_id_fkey FOREIGN KEY (blocker_id) REFERENCES auth.users(id) ON DELETE CASCADE;

--
-- Name: community_challenge_members community_challenge_members_challenge_id_fkey; Type: FK CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.community_challenge_members
    ADD CONSTRAINT community_challenge_members_challenge_id_fkey FOREIGN KEY (challenge_id) REFERENCES public.community_challenges(id) ON DELETE CASCADE;

--
-- Name: community_challenge_members community_challenge_members_user_id_fkey; Type: FK CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.community_challenge_members
    ADD CONSTRAINT community_challenge_members_user_id_fkey FOREIGN KEY (user_id) REFERENCES auth.users(id) ON DELETE CASCADE;

--
-- Name: community_comment_mentions community_comment_mentions_comment_id_fkey; Type: FK CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.community_comment_mentions
    ADD CONSTRAINT community_comment_mentions_comment_id_fkey FOREIGN KEY (comment_id) REFERENCES public.community_comments(id) ON DELETE CASCADE;

--
-- Name: community_comment_mentions community_comment_mentions_user_id_fkey; Type: FK CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.community_comment_mentions
    ADD CONSTRAINT community_comment_mentions_user_id_fkey FOREIGN KEY (user_id) REFERENCES public.community_profiles(user_id) ON DELETE CASCADE;

--
-- Name: community_comments community_comments_author_id_fkey; Type: FK CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.community_comments
    ADD CONSTRAINT community_comments_author_id_fkey FOREIGN KEY (author_id) REFERENCES public.community_profiles(user_id) ON DELETE CASCADE;

--
-- Name: community_comments community_comments_parent_id_fkey; Type: FK CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.community_comments
    ADD CONSTRAINT community_comments_parent_id_fkey FOREIGN KEY (parent_id) REFERENCES public.community_comments(id) ON DELETE CASCADE;

--
-- Name: community_comments community_comments_post_id_fkey; Type: FK CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.community_comments
    ADD CONSTRAINT community_comments_post_id_fkey FOREIGN KEY (post_id) REFERENCES public.community_posts(id) ON DELETE CASCADE;

--
-- Name: community_follows community_follows_followee_id_fkey; Type: FK CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.community_follows
    ADD CONSTRAINT community_follows_followee_id_fkey FOREIGN KEY (followee_id) REFERENCES public.community_profiles(user_id) ON DELETE CASCADE;

--
-- Name: community_follows community_follows_follower_id_fkey; Type: FK CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.community_follows
    ADD CONSTRAINT community_follows_follower_id_fkey FOREIGN KEY (follower_id) REFERENCES public.community_profiles(user_id) ON DELETE CASCADE;

--
-- Name: community_likes community_likes_post_id_fkey; Type: FK CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.community_likes
    ADD CONSTRAINT community_likes_post_id_fkey FOREIGN KEY (post_id) REFERENCES public.community_posts(id) ON DELETE CASCADE;

--
-- Name: community_likes community_likes_user_id_fkey; Type: FK CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.community_likes
    ADD CONSTRAINT community_likes_user_id_fkey FOREIGN KEY (user_id) REFERENCES auth.users(id) ON DELETE CASCADE;

--
-- Name: community_mutes community_mutes_muted_id_fkey; Type: FK CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.community_mutes
    ADD CONSTRAINT community_mutes_muted_id_fkey FOREIGN KEY (muted_id) REFERENCES auth.users(id) ON DELETE CASCADE;

--
-- Name: community_mutes community_mutes_user_id_fkey; Type: FK CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.community_mutes
    ADD CONSTRAINT community_mutes_user_id_fkey FOREIGN KEY (user_id) REFERENCES auth.users(id) ON DELETE CASCADE;

--
-- Name: community_notifications community_notifications_actor_id_fkey; Type: FK CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.community_notifications
    ADD CONSTRAINT community_notifications_actor_id_fkey FOREIGN KEY (actor_id) REFERENCES public.community_profiles(user_id) ON DELETE CASCADE;

--
-- Name: community_notifications community_notifications_challenge_id_fkey; Type: FK CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.community_notifications
    ADD CONSTRAINT community_notifications_challenge_id_fkey FOREIGN KEY (challenge_id) REFERENCES public.community_challenges(id) ON DELETE CASCADE;

--
-- Name: community_notifications community_notifications_comment_id_fkey; Type: FK CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.community_notifications
    ADD CONSTRAINT community_notifications_comment_id_fkey FOREIGN KEY (comment_id) REFERENCES public.community_comments(id) ON DELETE CASCADE;

--
-- Name: community_notifications community_notifications_post_id_fkey; Type: FK CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.community_notifications
    ADD CONSTRAINT community_notifications_post_id_fkey FOREIGN KEY (post_id) REFERENCES public.community_posts(id) ON DELETE CASCADE;

--
-- Name: community_notifications community_notifications_user_id_fkey; Type: FK CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.community_notifications
    ADD CONSTRAINT community_notifications_user_id_fkey FOREIGN KEY (user_id) REFERENCES auth.users(id) ON DELETE CASCADE;

--
-- Name: community_post_hides community_post_hides_post_id_fkey; Type: FK CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.community_post_hides
    ADD CONSTRAINT community_post_hides_post_id_fkey FOREIGN KEY (post_id) REFERENCES public.community_posts(id) ON DELETE CASCADE;

--
-- Name: community_post_hides community_post_hides_user_id_fkey; Type: FK CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.community_post_hides
    ADD CONSTRAINT community_post_hides_user_id_fkey FOREIGN KEY (user_id) REFERENCES auth.users(id) ON DELETE CASCADE;

--
-- Name: community_post_tries community_post_tries_post_id_fkey; Type: FK CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.community_post_tries
    ADD CONSTRAINT community_post_tries_post_id_fkey FOREIGN KEY (post_id) REFERENCES public.community_posts(id) ON DELETE CASCADE;

--
-- Name: community_post_tries community_post_tries_user_id_fkey; Type: FK CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.community_post_tries
    ADD CONSTRAINT community_post_tries_user_id_fkey FOREIGN KEY (user_id) REFERENCES auth.users(id) ON DELETE CASCADE;

--
-- Name: community_posts community_posts_art_id_fkey; Type: FK CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.community_posts
    ADD CONSTRAINT community_posts_art_id_fkey FOREIGN KEY (art_id) REFERENCES public.community_art(id) ON DELETE RESTRICT;

--
-- Name: community_posts community_posts_author_id_fkey; Type: FK CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.community_posts
    ADD CONSTRAINT community_posts_author_id_fkey FOREIGN KEY (author_id) REFERENCES public.community_profiles(user_id) ON DELETE CASCADE;

--
-- Name: community_profiles community_profiles_user_id_fkey; Type: FK CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.community_profiles
    ADD CONSTRAINT community_profiles_user_id_fkey FOREIGN KEY (user_id) REFERENCES auth.users(id) ON DELETE CASCADE;

--
-- Name: community_reports community_reports_comment_id_fkey; Type: FK CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.community_reports
    ADD CONSTRAINT community_reports_comment_id_fkey FOREIGN KEY (comment_id) REFERENCES public.community_comments(id) ON DELETE CASCADE;

--
-- Name: community_reports community_reports_post_id_fkey; Type: FK CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.community_reports
    ADD CONSTRAINT community_reports_post_id_fkey FOREIGN KEY (post_id) REFERENCES public.community_posts(id) ON DELETE CASCADE;

--
-- Name: community_reports community_reports_reported_user_id_fkey; Type: FK CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.community_reports
    ADD CONSTRAINT community_reports_reported_user_id_fkey FOREIGN KEY (reported_user_id) REFERENCES auth.users(id) ON DELETE CASCADE;

--
-- Name: community_reports community_reports_reporter_id_fkey; Type: FK CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.community_reports
    ADD CONSTRAINT community_reports_reporter_id_fkey FOREIGN KEY (reporter_id) REFERENCES auth.users(id) ON DELETE CASCADE;

--
-- Name: community_restrictions community_restrictions_user_id_fkey; Type: FK CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.community_restrictions
    ADD CONSTRAINT community_restrictions_user_id_fkey FOREIGN KEY (user_id) REFERENCES auth.users(id) ON DELETE CASCADE;

--
-- Name: community_review_requests community_review_requests_comment_id_fkey; Type: FK CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.community_review_requests
    ADD CONSTRAINT community_review_requests_comment_id_fkey FOREIGN KEY (comment_id) REFERENCES public.community_comments(id) ON DELETE CASCADE;

--
-- Name: community_review_requests community_review_requests_post_id_fkey; Type: FK CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.community_review_requests
    ADD CONSTRAINT community_review_requests_post_id_fkey FOREIGN KEY (post_id) REFERENCES public.community_posts(id) ON DELETE CASCADE;

--
-- Name: community_review_requests community_review_requests_requester_id_fkey; Type: FK CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.community_review_requests
    ADD CONSTRAINT community_review_requests_requester_id_fkey FOREIGN KEY (requester_id) REFERENCES auth.users(id) ON DELETE CASCADE;

--
-- Name: community_saves community_saves_post_id_fkey; Type: FK CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.community_saves
    ADD CONSTRAINT community_saves_post_id_fkey FOREIGN KEY (post_id) REFERENCES public.community_posts(id) ON DELETE CASCADE;

--
-- Name: community_saves community_saves_user_id_fkey; Type: FK CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.community_saves
    ADD CONSTRAINT community_saves_user_id_fkey FOREIGN KEY (user_id) REFERENCES auth.users(id) ON DELETE CASCADE;

--
-- Name: community_settings community_settings_user_id_fkey; Type: FK CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.community_settings
    ADD CONSTRAINT community_settings_user_id_fkey FOREIGN KEY (user_id) REFERENCES auth.users(id) ON DELETE CASCADE;

--
-- Name: daily_logs daily_logs_user_id_fkey; Type: FK CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.daily_logs
    ADD CONSTRAINT daily_logs_user_id_fkey FOREIGN KEY (user_id) REFERENCES auth.users(id) ON DELETE CASCADE;

--
-- Name: dm_messages dm_messages_sender_id_fkey; Type: FK CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.dm_messages
    ADD CONSTRAINT dm_messages_sender_id_fkey FOREIGN KEY (sender_id) REFERENCES auth.users(id) ON DELETE CASCADE;

--
-- Name: dm_messages dm_messages_thread_id_fkey; Type: FK CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.dm_messages
    ADD CONSTRAINT dm_messages_thread_id_fkey FOREIGN KEY (thread_id) REFERENCES public.dm_threads(id) ON DELETE CASCADE;

--
-- Name: dm_threads dm_threads_user_a_fkey; Type: FK CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.dm_threads
    ADD CONSTRAINT dm_threads_user_a_fkey FOREIGN KEY (user_a) REFERENCES public.community_profiles(user_id) ON DELETE CASCADE;

--
-- Name: dm_threads dm_threads_user_b_fkey; Type: FK CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.dm_threads
    ADD CONSTRAINT dm_threads_user_b_fkey FOREIGN KEY (user_b) REFERENCES public.community_profiles(user_id) ON DELETE CASCADE;

--
-- Name: entitlements entitlements_user_id_fkey; Type: FK CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.entitlements
    ADD CONSTRAINT entitlements_user_id_fkey FOREIGN KEY (user_id) REFERENCES auth.users(id) ON DELETE CASCADE;

--
-- Name: exercise_favorites exercise_favorites_exercise_id_fkey; Type: FK CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.exercise_favorites
    ADD CONSTRAINT exercise_favorites_exercise_id_fkey FOREIGN KEY (exercise_id) REFERENCES public.exercises(id) ON DELETE CASCADE;

--
-- Name: exercise_favorites exercise_favorites_user_id_fkey; Type: FK CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.exercise_favorites
    ADD CONSTRAINT exercise_favorites_user_id_fkey FOREIGN KEY (user_id) REFERENCES auth.users(id) ON DELETE CASCADE;

--
-- Name: exercise_guide_content exercise_guide_content_exercise_id_fkey; Type: FK CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.exercise_guide_content
    ADD CONSTRAINT exercise_guide_content_exercise_id_fkey FOREIGN KEY (exercise_id) REFERENCES public.exercises(id) ON DELETE CASCADE;

--
-- Name: exercise_media_content exercise_media_content_media_id_fkey; Type: FK CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.exercise_media_content
    ADD CONSTRAINT exercise_media_content_media_id_fkey FOREIGN KEY (media_id) REFERENCES public.exercise_media(id) ON DELETE CASCADE;

--
-- Name: exercise_media exercise_media_exercise_id_fkey; Type: FK CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.exercise_media
    ADD CONSTRAINT exercise_media_exercise_id_fkey FOREIGN KEY (exercise_id) REFERENCES public.exercises(id) ON DELETE CASCADE;

--
-- Name: exercises exercises_user_id_fkey; Type: FK CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.exercises
    ADD CONSTRAINT exercises_user_id_fkey FOREIGN KEY (user_id) REFERENCES auth.users(id) ON DELETE CASCADE;

--
-- Name: food_items food_items_user_id_fkey; Type: FK CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.food_items
    ADD CONSTRAINT food_items_user_id_fkey FOREIGN KEY (user_id) REFERENCES auth.users(id) ON DELETE CASCADE;

--
-- Name: grocery_items grocery_items_user_id_fkey; Type: FK CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.grocery_items
    ADD CONSTRAINT grocery_items_user_id_fkey FOREIGN KEY (user_id) REFERENCES auth.users(id) ON DELETE CASCADE;

--
-- Name: habit_nudges habit_nudges_user_id_fkey; Type: FK CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.habit_nudges
    ADD CONSTRAINT habit_nudges_user_id_fkey FOREIGN KEY (user_id) REFERENCES auth.users(id) ON DELETE CASCADE;

--
-- Name: koa_pause_log koa_pause_log_user_id_fkey; Type: FK CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.koa_pause_log
    ADD CONSTRAINT koa_pause_log_user_id_fkey FOREIGN KEY (user_id) REFERENCES auth.users(id) ON DELETE CASCADE;

--
-- Name: koa_pauses koa_pauses_user_id_fkey; Type: FK CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.koa_pauses
    ADD CONSTRAINT koa_pauses_user_id_fkey FOREIGN KEY (user_id) REFERENCES auth.users(id) ON DELETE CASCADE;

--
-- Name: mascot_inventory mascot_inventory_user_id_fkey; Type: FK CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.mascot_inventory
    ADD CONSTRAINT mascot_inventory_user_id_fkey FOREIGN KEY (user_id) REFERENCES auth.users(id) ON DELETE CASCADE;

--
-- Name: mascot_transactions mascot_transactions_user_id_fkey; Type: FK CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.mascot_transactions
    ADD CONSTRAINT mascot_transactions_user_id_fkey FOREIGN KEY (user_id) REFERENCES auth.users(id) ON DELETE CASCADE;

--
-- Name: meal_entries meal_entries_user_id_fkey; Type: FK CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.meal_entries
    ADD CONSTRAINT meal_entries_user_id_fkey FOREIGN KEY (user_id) REFERENCES auth.users(id) ON DELETE CASCADE;

--
-- Name: meal_entry_items meal_entry_items_food_item_id_fkey; Type: FK CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.meal_entry_items
    ADD CONSTRAINT meal_entry_items_food_item_id_fkey FOREIGN KEY (food_item_id) REFERENCES public.food_items(id) ON DELETE SET NULL;

--
-- Name: meal_entry_items meal_entry_items_meal_entry_id_fkey; Type: FK CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.meal_entry_items
    ADD CONSTRAINT meal_entry_items_meal_entry_id_fkey FOREIGN KEY (meal_entry_id) REFERENCES public.meal_entries(id) ON DELETE CASCADE;

--
-- Name: meal_plan_items meal_plan_items_food_item_id_fkey; Type: FK CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.meal_plan_items
    ADD CONSTRAINT meal_plan_items_food_item_id_fkey FOREIGN KEY (food_item_id) REFERENCES public.food_items(id) ON DELETE SET NULL;

--
-- Name: meal_plan_items meal_plan_items_meal_plan_id_fkey; Type: FK CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.meal_plan_items
    ADD CONSTRAINT meal_plan_items_meal_plan_id_fkey FOREIGN KEY (meal_plan_id) REFERENCES public.meal_plans(id) ON DELETE CASCADE;

--
-- Name: meal_plans meal_plans_user_id_fkey; Type: FK CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.meal_plans
    ADD CONSTRAINT meal_plans_user_id_fkey FOREIGN KEY (user_id) REFERENCES auth.users(id) ON DELETE CASCADE;

--
-- Name: plan_day_overrides plan_day_overrides_template_id_fkey; Type: FK CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.plan_day_overrides
    ADD CONSTRAINT plan_day_overrides_template_id_fkey FOREIGN KEY (template_id) REFERENCES public.workout_templates(id) ON DELETE CASCADE;

--
-- Name: plan_day_overrides plan_day_overrides_user_id_fkey; Type: FK CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.plan_day_overrides
    ADD CONSTRAINT plan_day_overrides_user_id_fkey FOREIGN KEY (user_id) REFERENCES auth.users(id) ON DELETE CASCADE;

--
-- Name: profiles profiles_user_id_fkey; Type: FK CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.profiles
    ADD CONSTRAINT profiles_user_id_fkey FOREIGN KEY (user_id) REFERENCES auth.users(id) ON DELETE CASCADE;

--
-- Name: progress_photos progress_photos_user_id_fkey; Type: FK CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.progress_photos
    ADD CONSTRAINT progress_photos_user_id_fkey FOREIGN KEY (user_id) REFERENCES auth.users(id) ON DELETE CASCADE;

--
-- Name: routine_days routine_days_template_id_fkey; Type: FK CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.routine_days
    ADD CONSTRAINT routine_days_template_id_fkey FOREIGN KEY (template_id) REFERENCES public.workout_templates(id) ON DELETE CASCADE;

--
-- Name: routine_days routine_days_user_id_fkey; Type: FK CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.routine_days
    ADD CONSTRAINT routine_days_user_id_fkey FOREIGN KEY (user_id) REFERENCES auth.users(id) ON DELETE CASCADE;

--
-- Name: scan_history scan_history_user_id_fkey; Type: FK CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.scan_history
    ADD CONSTRAINT scan_history_user_id_fkey FOREIGN KEY (user_id) REFERENCES auth.users(id) ON DELETE CASCADE;

--
-- Name: sleep_logs sleep_logs_user_id_fkey; Type: FK CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.sleep_logs
    ADD CONSTRAINT sleep_logs_user_id_fkey FOREIGN KEY (user_id) REFERENCES auth.users(id) ON DELETE CASCADE;

--
-- Name: streak_freezes streak_freezes_user_id_fkey; Type: FK CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.streak_freezes
    ADD CONSTRAINT streak_freezes_user_id_fkey FOREIGN KEY (user_id) REFERENCES auth.users(id) ON DELETE CASCADE;

--
-- Name: supplement_intake_logs supplement_intake_logs_supplement_id_fkey; Type: FK CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.supplement_intake_logs
    ADD CONSTRAINT supplement_intake_logs_supplement_id_fkey FOREIGN KEY (supplement_id) REFERENCES public.supplements(id) ON DELETE CASCADE;

--
-- Name: supplement_intake_logs supplement_intake_logs_user_id_fkey; Type: FK CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.supplement_intake_logs
    ADD CONSTRAINT supplement_intake_logs_user_id_fkey FOREIGN KEY (user_id) REFERENCES auth.users(id) ON DELETE CASCADE;

--
-- Name: supplements supplements_user_id_fkey; Type: FK CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.supplements
    ADD CONSTRAINT supplements_user_id_fkey FOREIGN KEY (user_id) REFERENCES auth.users(id) ON DELETE CASCADE;

--
-- Name: water_logs water_logs_user_id_fkey; Type: FK CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.water_logs
    ADD CONSTRAINT water_logs_user_id_fkey FOREIGN KEY (user_id) REFERENCES auth.users(id) ON DELETE CASCADE;

--
-- Name: wearable_sources wearable_sources_user_id_fkey; Type: FK CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.wearable_sources
    ADD CONSTRAINT wearable_sources_user_id_fkey FOREIGN KEY (user_id) REFERENCES auth.users(id) ON DELETE CASCADE;

--
-- Name: weekly_challenges weekly_challenges_user_id_fkey; Type: FK CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.weekly_challenges
    ADD CONSTRAINT weekly_challenges_user_id_fkey FOREIGN KEY (user_id) REFERENCES auth.users(id) ON DELETE CASCADE;

--
-- Name: weekly_reviews weekly_reviews_user_id_fkey; Type: FK CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.weekly_reviews
    ADD CONSTRAINT weekly_reviews_user_id_fkey FOREIGN KEY (user_id) REFERENCES auth.users(id) ON DELETE CASCADE;

--
-- Name: weight_logs weight_logs_user_id_fkey; Type: FK CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.weight_logs
    ADD CONSTRAINT weight_logs_user_id_fkey FOREIGN KEY (user_id) REFERENCES auth.users(id) ON DELETE CASCADE;

--
-- Name: workout_sessions workout_sessions_template_id_fkey; Type: FK CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.workout_sessions
    ADD CONSTRAINT workout_sessions_template_id_fkey FOREIGN KEY (template_id) REFERENCES public.workout_templates(id) ON DELETE SET NULL;

--
-- Name: workout_sessions workout_sessions_user_id_fkey; Type: FK CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.workout_sessions
    ADD CONSTRAINT workout_sessions_user_id_fkey FOREIGN KEY (user_id) REFERENCES auth.users(id) ON DELETE CASCADE;

--
-- Name: workout_templates workout_templates_user_id_fkey; Type: FK CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.workout_templates
    ADD CONSTRAINT workout_templates_user_id_fkey FOREIGN KEY (user_id) REFERENCES auth.users(id) ON DELETE CASCADE;

--
-- Name: reward_prices Anyone can read reward prices; Type: POLICY; Schema: public; Owner: -
--

CREATE POLICY "Anyone can read reward prices" ON public.reward_prices FOR SELECT USING ((auth.uid() IS NOT NULL));

--
-- Name: shop_prices Anyone signed in can read prices; Type: POLICY; Schema: public; Owner: -
--

CREATE POLICY "Anyone signed in can read prices" ON public.shop_prices FOR SELECT TO authenticated USING (true);

--
-- Name: community_comments Authors and post owners delete comments; Type: POLICY; Schema: public; Owner: -
--

CREATE POLICY "Authors and post owners delete comments" ON public.community_comments FOR DELETE TO authenticated USING (((auth.uid() = author_id) OR (EXISTS ( SELECT 1
   FROM public.community_posts p
  WHERE ((p.id = community_comments.post_id) AND (p.author_id = auth.uid()))))));

--
-- Name: community_posts Authors delete their own posts; Type: POLICY; Schema: public; Owner: -
--

CREATE POLICY "Authors delete their own posts" ON public.community_posts FOR DELETE TO authenticated USING ((auth.uid() = author_id));

--
-- Name: community_review_requests Authors see their own review requests; Type: POLICY; Schema: public; Owner: -
--

CREATE POLICY "Authors see their own review requests" ON public.community_review_requests FOR SELECT TO authenticated USING ((auth.uid() = requester_id));

--
-- Name: body_checks Body check points at own photo; Type: POLICY; Schema: public; Owner: -
--

CREATE POLICY "Body check points at own photo" ON public.body_checks AS RESTRICTIVE FOR INSERT WITH CHECK ((EXISTS ( SELECT 1
   FROM public.progress_photos ph
  WHERE ((ph.id = body_checks.photo_id) AND (ph.user_id = auth.uid())))));

--
-- Name: body_checks Body check update points at own photo; Type: POLICY; Schema: public; Owner: -
--

CREATE POLICY "Body check update points at own photo" ON public.body_checks AS RESTRICTIVE FOR UPDATE USING (true) WITH CHECK ((EXISTS ( SELECT 1
   FROM public.progress_photos ph
  WHERE ((ph.id = body_checks.photo_id) AND (ph.user_id = auth.uid())))));

--
-- Name: plan_day_overrides Day override points at own template; Type: POLICY; Schema: public; Owner: -
--

CREATE POLICY "Day override points at own template" ON public.plan_day_overrides AS RESTRICTIVE FOR INSERT WITH CHECK (((template_id IS NULL) OR (EXISTS ( SELECT 1
   FROM public.workout_templates t
  WHERE ((t.id = plan_day_overrides.template_id) AND (t.user_id = auth.uid()))))));

--
-- Name: plan_day_overrides Day override update points at own template; Type: POLICY; Schema: public; Owner: -
--

CREATE POLICY "Day override update points at own template" ON public.plan_day_overrides AS RESTRICTIVE FOR UPDATE USING (true) WITH CHECK (((template_id IS NULL) OR (EXISTS ( SELECT 1
   FROM public.workout_templates t
  WHERE ((t.id = plan_day_overrides.template_id) AND (t.user_id = auth.uid()))))));

--
-- Name: supplement_intake_logs Intake log points at own supplement; Type: POLICY; Schema: public; Owner: -
--

CREATE POLICY "Intake log points at own supplement" ON public.supplement_intake_logs AS RESTRICTIVE FOR INSERT WITH CHECK ((EXISTS ( SELECT 1
   FROM public.supplements s
  WHERE ((s.id = supplement_intake_logs.supplement_id) AND (s.user_id = auth.uid())))));

--
-- Name: supplement_intake_logs Intake log update points at own supplement; Type: POLICY; Schema: public; Owner: -
--

CREATE POLICY "Intake log update points at own supplement" ON public.supplement_intake_logs AS RESTRICTIVE FOR UPDATE USING (true) WITH CHECK ((EXISTS ( SELECT 1
   FROM public.supplements s
  WHERE ((s.id = supplement_intake_logs.supplement_id) AND (s.user_id = auth.uid())))));

--
-- Name: meal_entry_items Meal item points at visible food; Type: POLICY; Schema: public; Owner: -
--

CREATE POLICY "Meal item points at visible food" ON public.meal_entry_items AS RESTRICTIVE FOR INSERT WITH CHECK (((food_item_id IS NULL) OR (EXISTS ( SELECT 1
   FROM public.food_items f
  WHERE ((f.id = meal_entry_items.food_item_id) AND ((f.user_id IS NULL) OR (f.user_id = auth.uid())))))));

--
-- Name: meal_entry_items Meal item update points at visible food; Type: POLICY; Schema: public; Owner: -
--

CREATE POLICY "Meal item update points at visible food" ON public.meal_entry_items AS RESTRICTIVE FOR UPDATE USING (true) WITH CHECK (((food_item_id IS NULL) OR (EXISTS ( SELECT 1
   FROM public.food_items f
  WHERE ((f.id = meal_entry_items.food_item_id) AND ((f.user_id IS NULL) OR (f.user_id = auth.uid())))))));

--
-- Name: community_comments No new comments when the author turned them off; Type: POLICY; Schema: public; Owner: -
--

CREATE POLICY "No new comments when the author turned them off" ON public.community_comments AS RESTRICTIVE FOR INSERT TO authenticated WITH CHECK ((NOT (EXISTS ( SELECT 1
   FROM public.community_posts p
  WHERE ((p.id = community_comments.post_id) AND p.comments_off AND (p.author_id <> auth.uid()))))));

--
-- Name: dm_messages Participants read their messages; Type: POLICY; Schema: public; Owner: -
--

CREATE POLICY "Participants read their messages" ON public.dm_messages FOR SELECT TO authenticated USING ((EXISTS ( SELECT 1
   FROM public.dm_threads t
  WHERE ((t.id = dm_messages.thread_id) AND ((auth.uid() = t.user_a) OR (auth.uid() = t.user_b)) AND (NOT public.community_blocked_between(t.user_a, t.user_b))))));

--
-- Name: dm_threads Participants read their threads; Type: POLICY; Schema: public; Owner: -
--

CREATE POLICY "Participants read their threads" ON public.dm_threads FOR SELECT TO authenticated USING ((((auth.uid() = user_a) OR (auth.uid() = user_b)) AND (NOT public.community_blocked_between(user_a, user_b))));

--
-- Name: meal_plan_items Plan item points at visible food; Type: POLICY; Schema: public; Owner: -
--

CREATE POLICY "Plan item points at visible food" ON public.meal_plan_items AS RESTRICTIVE FOR INSERT WITH CHECK (((food_item_id IS NULL) OR (EXISTS ( SELECT 1
   FROM public.food_items f
  WHERE ((f.id = meal_plan_items.food_item_id) AND ((f.user_id IS NULL) OR (f.user_id = auth.uid())))))));

--
-- Name: meal_plan_items Plan item update points at visible food; Type: POLICY; Schema: public; Owner: -
--

CREATE POLICY "Plan item update points at visible food" ON public.meal_plan_items AS RESTRICTIVE FOR UPDATE USING (true) WITH CHECK (((food_item_id IS NULL) OR (EXISTS ( SELECT 1
   FROM public.food_items f
  WHERE ((f.id = meal_plan_items.food_item_id) AND ((f.user_id IS NULL) OR (f.user_id = auth.uid())))))));

--
-- Name: community_comments Readers see comments on visible posts; Type: POLICY; Schema: public; Owner: -
--

CREATE POLICY "Readers see comments on visible posts" ON public.community_comments FOR SELECT TO authenticated USING (((EXISTS ( SELECT 1
   FROM public.community_posts p
  WHERE (p.id = community_comments.post_id))) AND ((author_id = auth.uid()) OR ((NOT hidden) AND (NOT public.community_blocked_between(auth.uid(), author_id))))));

--
-- Name: community_comment_mentions Readers see mentions on comments they can read; Type: POLICY; Schema: public; Owner: -
--

CREATE POLICY "Readers see mentions on comments they can read" ON public.community_comment_mentions FOR SELECT TO authenticated USING (((EXISTS ( SELECT 1
   FROM public.community_comments c
  WHERE (c.id = community_comment_mentions.comment_id))) AND (NOT public.community_blocked_between(auth.uid(), user_id))));

--
-- Name: community_posts Readers see visible posts; Type: POLICY; Schema: public; Owner: -
--

CREATE POLICY "Readers see visible posts" ON public.community_posts FOR SELECT TO authenticated USING (((author_id = auth.uid()) OR ((NOT hidden) AND (NOT public.community_blocked_between(auth.uid(), author_id)) AND ((visibility = 'public'::text) OR (EXISTS ( SELECT 1
   FROM public.community_follows f
  WHERE ((f.follower_id = auth.uid()) AND (f.followee_id = community_posts.author_id))))))));

--
-- Name: routine_days Routine day points at own template; Type: POLICY; Schema: public; Owner: -
--

CREATE POLICY "Routine day points at own template" ON public.routine_days AS RESTRICTIVE FOR INSERT WITH CHECK (((template_id IS NULL) OR (EXISTS ( SELECT 1
   FROM public.workout_templates t
  WHERE ((t.id = routine_days.template_id) AND (t.user_id = auth.uid()))))));

--
-- Name: routine_days Routine day update points at own template; Type: POLICY; Schema: public; Owner: -
--

CREATE POLICY "Routine day update points at own template" ON public.routine_days AS RESTRICTIVE FOR UPDATE USING (true) WITH CHECK (((template_id IS NULL) OR (EXISTS ( SELECT 1
   FROM public.workout_templates t
  WHERE ((t.id = routine_days.template_id) AND (t.user_id = auth.uid()))))));

--
-- Name: workout_sessions Session points at own template; Type: POLICY; Schema: public; Owner: -
--

CREATE POLICY "Session points at own template" ON public.workout_sessions AS RESTRICTIVE FOR INSERT WITH CHECK (((template_id IS NULL) OR (EXISTS ( SELECT 1
   FROM public.workout_templates t
  WHERE ((t.id = workout_sessions.template_id) AND (t.user_id = auth.uid()))))));

--
-- Name: workout_sessions Session update points at own template; Type: POLICY; Schema: public; Owner: -
--

CREATE POLICY "Session update points at own template" ON public.workout_sessions AS RESTRICTIVE FOR UPDATE USING (true) WITH CHECK (((template_id IS NULL) OR (EXISTS ( SELECT 1
   FROM public.workout_templates t
  WHERE ((t.id = workout_sessions.template_id) AND (t.user_id = auth.uid()))))));

--
-- Name: community_challenges Signed-in users can read challenges; Type: POLICY; Schema: public; Owner: -
--

CREATE POLICY "Signed-in users can read challenges" ON public.community_challenges FOR SELECT TO authenticated USING (true);

--
-- Name: community_profiles Signed-in users can read community profiles; Type: POLICY; Schema: public; Owner: -
--

CREATE POLICY "Signed-in users can read community profiles" ON public.community_profiles FOR SELECT TO authenticated USING (true);

--
-- Name: community_follows Signed-in users can read follows; Type: POLICY; Schema: public; Owner: -
--

CREATE POLICY "Signed-in users can read follows" ON public.community_follows FOR SELECT TO authenticated USING (true);

--
-- Name: community_art Signed-in users read the art library; Type: POLICY; Schema: public; Owner: -
--

CREATE POLICY "Signed-in users read the art library" ON public.community_art FOR SELECT TO authenticated USING (true);

--
-- Name: community_blocks Users block for themselves; Type: POLICY; Schema: public; Owner: -
--

CREATE POLICY "Users block for themselves" ON public.community_blocks FOR INSERT TO authenticated WITH CHECK ((auth.uid() = blocker_id));

--
-- Name: biometric_samples Users can CRUD own biometrics; Type: POLICY; Schema: public; Owner: -
--

CREATE POLICY "Users can CRUD own biometrics" ON public.biometric_samples USING ((auth.uid() = user_id)) WITH CHECK ((auth.uid() = user_id));

--
-- Name: body_checks Users can CRUD own body checks; Type: POLICY; Schema: public; Owner: -
--

CREATE POLICY "Users can CRUD own body checks" ON public.body_checks USING ((auth.uid() = user_id)) WITH CHECK ((auth.uid() = user_id));

--
-- Name: ai_conversations Users can CRUD own conversations; Type: POLICY; Schema: public; Owner: -
--

CREATE POLICY "Users can CRUD own conversations" ON public.ai_conversations USING ((auth.uid() = user_id)) WITH CHECK ((auth.uid() = user_id));

--
-- Name: daily_logs Users can CRUD own daily logs; Type: POLICY; Schema: public; Owner: -
--

CREATE POLICY "Users can CRUD own daily logs" ON public.daily_logs USING ((auth.uid() = user_id)) WITH CHECK ((auth.uid() = user_id));

--
-- Name: grocery_items Users can CRUD own grocery items; Type: POLICY; Schema: public; Owner: -
--

CREATE POLICY "Users can CRUD own grocery items" ON public.grocery_items USING ((auth.uid() = user_id)) WITH CHECK ((auth.uid() = user_id));

--
-- Name: supplement_intake_logs Users can CRUD own intake logs; Type: POLICY; Schema: public; Owner: -
--

CREATE POLICY "Users can CRUD own intake logs" ON public.supplement_intake_logs USING ((auth.uid() = user_id)) WITH CHECK ((auth.uid() = user_id));

--
-- Name: meal_entry_items Users can CRUD own meal items; Type: POLICY; Schema: public; Owner: -
--

CREATE POLICY "Users can CRUD own meal items" ON public.meal_entry_items USING ((EXISTS ( SELECT 1
   FROM public.meal_entries
  WHERE ((meal_entries.id = meal_entry_items.meal_entry_id) AND (meal_entries.user_id = auth.uid()))))) WITH CHECK ((EXISTS ( SELECT 1
   FROM public.meal_entries
  WHERE ((meal_entries.id = meal_entry_items.meal_entry_id) AND (meal_entries.user_id = auth.uid())))));

--
-- Name: meal_plan_items Users can CRUD own meal plan items; Type: POLICY; Schema: public; Owner: -
--

CREATE POLICY "Users can CRUD own meal plan items" ON public.meal_plan_items USING ((EXISTS ( SELECT 1
   FROM public.meal_plans
  WHERE ((meal_plans.id = meal_plan_items.meal_plan_id) AND (meal_plans.user_id = auth.uid()))))) WITH CHECK ((EXISTS ( SELECT 1
   FROM public.meal_plans
  WHERE ((meal_plans.id = meal_plan_items.meal_plan_id) AND (meal_plans.user_id = auth.uid())))));

--
-- Name: meal_plans Users can CRUD own meal plans; Type: POLICY; Schema: public; Owner: -
--

CREATE POLICY "Users can CRUD own meal plans" ON public.meal_plans USING ((auth.uid() = user_id)) WITH CHECK ((auth.uid() = user_id));

--
-- Name: meal_entries Users can CRUD own meals; Type: POLICY; Schema: public; Owner: -
--

CREATE POLICY "Users can CRUD own meals" ON public.meal_entries USING ((auth.uid() = user_id)) WITH CHECK ((auth.uid() = user_id));

--
-- Name: body_measurements Users can CRUD own measurements; Type: POLICY; Schema: public; Owner: -
--

CREATE POLICY "Users can CRUD own measurements" ON public.body_measurements USING ((auth.uid() = user_id)) WITH CHECK ((auth.uid() = user_id));

--
-- Name: ai_messages Users can CRUD own messages; Type: POLICY; Schema: public; Owner: -
--

CREATE POLICY "Users can CRUD own messages" ON public.ai_messages USING ((EXISTS ( SELECT 1
   FROM public.ai_conversations
  WHERE ((ai_conversations.id = ai_messages.conversation_id) AND (ai_conversations.user_id = auth.uid()))))) WITH CHECK ((EXISTS ( SELECT 1
   FROM public.ai_conversations
  WHERE ((ai_conversations.id = ai_messages.conversation_id) AND (ai_conversations.user_id = auth.uid())))));

--
-- Name: habit_nudges Users can CRUD own nudges; Type: POLICY; Schema: public; Owner: -
--

CREATE POLICY "Users can CRUD own nudges" ON public.habit_nudges USING ((auth.uid() = user_id)) WITH CHECK ((auth.uid() = user_id));

--
-- Name: progress_photos Users can CRUD own photos; Type: POLICY; Schema: public; Owner: -
--

CREATE POLICY "Users can CRUD own photos" ON public.progress_photos USING ((auth.uid() = user_id)) WITH CHECK ((auth.uid() = user_id));

--
-- Name: plan_day_overrides Users can CRUD own plan day overrides; Type: POLICY; Schema: public; Owner: -
--

CREATE POLICY "Users can CRUD own plan day overrides" ON public.plan_day_overrides USING ((auth.uid() = user_id)) WITH CHECK ((auth.uid() = user_id));

--
-- Name: weekly_reviews Users can CRUD own reviews; Type: POLICY; Schema: public; Owner: -
--

CREATE POLICY "Users can CRUD own reviews" ON public.weekly_reviews USING ((auth.uid() = user_id)) WITH CHECK ((auth.uid() = user_id));

--
-- Name: routine_days Users can CRUD own routine days; Type: POLICY; Schema: public; Owner: -
--

CREATE POLICY "Users can CRUD own routine days" ON public.routine_days USING ((auth.uid() = user_id)) WITH CHECK ((auth.uid() = user_id));

--
-- Name: scan_history Users can CRUD own scan history; Type: POLICY; Schema: public; Owner: -
--

CREATE POLICY "Users can CRUD own scan history" ON public.scan_history USING ((auth.uid() = user_id)) WITH CHECK ((auth.uid() = user_id));

--
-- Name: workout_sessions Users can CRUD own sessions; Type: POLICY; Schema: public; Owner: -
--

CREATE POLICY "Users can CRUD own sessions" ON public.workout_sessions USING ((auth.uid() = user_id)) WITH CHECK ((auth.uid() = user_id));

--
-- Name: sleep_logs Users can CRUD own sleep; Type: POLICY; Schema: public; Owner: -
--

CREATE POLICY "Users can CRUD own sleep" ON public.sleep_logs USING ((auth.uid() = user_id)) WITH CHECK ((auth.uid() = user_id));

--
-- Name: supplements Users can CRUD own supplements; Type: POLICY; Schema: public; Owner: -
--

CREATE POLICY "Users can CRUD own supplements" ON public.supplements USING ((auth.uid() = user_id)) WITH CHECK ((auth.uid() = user_id));

--
-- Name: workout_templates Users can CRUD own templates; Type: POLICY; Schema: public; Owner: -
--

CREATE POLICY "Users can CRUD own templates" ON public.workout_templates USING ((auth.uid() = user_id)) WITH CHECK ((auth.uid() = user_id));

--
-- Name: water_logs Users can CRUD own water logs; Type: POLICY; Schema: public; Owner: -
--

CREATE POLICY "Users can CRUD own water logs" ON public.water_logs USING ((auth.uid() = user_id)) WITH CHECK ((auth.uid() = user_id));

--
-- Name: wearable_sources Users can CRUD own wearables; Type: POLICY; Schema: public; Owner: -
--

CREATE POLICY "Users can CRUD own wearables" ON public.wearable_sources USING ((auth.uid() = user_id)) WITH CHECK ((auth.uid() = user_id));

--
-- Name: weight_logs Users can CRUD own weight logs; Type: POLICY; Schema: public; Owner: -
--

CREATE POLICY "Users can CRUD own weight logs" ON public.weight_logs USING ((auth.uid() = user_id)) WITH CHECK ((auth.uid() = user_id));

--
-- Name: awards Users can delete own awards; Type: POLICY; Schema: public; Owner: -
--

CREATE POLICY "Users can delete own awards" ON public.awards FOR DELETE USING ((auth.uid() = user_id));

--
-- Name: weekly_challenges Users can delete own challenges; Type: POLICY; Schema: public; Owner: -
--

CREATE POLICY "Users can delete own challenges" ON public.weekly_challenges FOR DELETE USING ((auth.uid() = user_id));

--
-- Name: coach_memory Users can delete own coach memory; Type: POLICY; Schema: public; Owner: -
--

CREATE POLICY "Users can delete own coach memory" ON public.coach_memory FOR DELETE USING ((auth.uid() = user_id));

--
-- Name: exercises Users can delete own exercises; Type: POLICY; Schema: public; Owner: -
--

CREATE POLICY "Users can delete own exercises" ON public.exercises FOR DELETE USING ((auth.uid() = user_id));

--
-- Name: food_items Users can delete own food items; Type: POLICY; Schema: public; Owner: -
--

CREATE POLICY "Users can delete own food items" ON public.food_items FOR DELETE USING ((auth.uid() = user_id));

--
-- Name: profiles Users can delete own profile; Type: POLICY; Schema: public; Owner: -
--

CREATE POLICY "Users can delete own profile" ON public.profiles FOR DELETE USING ((auth.uid() = user_id));

--
-- Name: exercises Users can insert exercises; Type: POLICY; Schema: public; Owner: -
--

CREATE POLICY "Users can insert exercises" ON public.exercises FOR INSERT WITH CHECK ((auth.uid() = user_id));

--
-- Name: food_items Users can insert food items; Type: POLICY; Schema: public; Owner: -
--

CREATE POLICY "Users can insert food items" ON public.food_items FOR INSERT WITH CHECK ((auth.uid() = user_id));

--
-- Name: awards Users can insert own awards; Type: POLICY; Schema: public; Owner: -
--

CREATE POLICY "Users can insert own awards" ON public.awards FOR INSERT WITH CHECK ((auth.uid() = user_id));

--
-- Name: weekly_challenges Users can insert own challenges; Type: POLICY; Schema: public; Owner: -
--

CREATE POLICY "Users can insert own challenges" ON public.weekly_challenges FOR INSERT WITH CHECK ((auth.uid() = user_id));

--
-- Name: app_feedback Users can insert own feedback; Type: POLICY; Schema: public; Owner: -
--

CREATE POLICY "Users can insert own feedback" ON public.app_feedback FOR INSERT TO authenticated WITH CHECK (((auth.uid() = user_id) AND (status = 'new'::text) AND (admin_note IS NULL)));

--
-- Name: profiles Users can insert own profile; Type: POLICY; Schema: public; Owner: -
--

CREATE POLICY "Users can insert own profile" ON public.profiles FOR INSERT WITH CHECK ((auth.uid() = user_id));

--
-- Name: app_feedback Users can read own feedback; Type: POLICY; Schema: public; Owner: -
--

CREATE POLICY "Users can read own feedback" ON public.app_feedback FOR SELECT TO authenticated USING ((auth.uid() = user_id));

--
-- Name: weekly_challenges Users can update own challenges; Type: POLICY; Schema: public; Owner: -
--

CREATE POLICY "Users can update own challenges" ON public.weekly_challenges FOR UPDATE USING ((auth.uid() = user_id));

--
-- Name: exercises Users can update own exercises; Type: POLICY; Schema: public; Owner: -
--

CREATE POLICY "Users can update own exercises" ON public.exercises FOR UPDATE USING ((auth.uid() = user_id));

--
-- Name: food_items Users can update own food items; Type: POLICY; Schema: public; Owner: -
--

CREATE POLICY "Users can update own food items" ON public.food_items FOR UPDATE USING ((auth.uid() = user_id));

--
-- Name: mascot_inventory Users can update own mascot inventory; Type: POLICY; Schema: public; Owner: -
--

CREATE POLICY "Users can update own mascot inventory" ON public.mascot_inventory FOR UPDATE USING ((auth.uid() = user_id));

--
-- Name: profiles Users can update own profile; Type: POLICY; Schema: public; Owner: -
--

CREATE POLICY "Users can update own profile" ON public.profiles FOR UPDATE USING ((auth.uid() = user_id));

--
-- Name: exercise_media_content Users can view captions for visible media; Type: POLICY; Schema: public; Owner: -
--

CREATE POLICY "Users can view captions for visible media" ON public.exercise_media_content FOR SELECT USING ((EXISTS ( SELECT 1
   FROM (public.exercise_media m
     JOIN public.exercises e ON ((e.id = m.exercise_id)))
  WHERE ((m.id = exercise_media_content.media_id) AND ((e.user_id IS NULL) OR (e.user_id = auth.uid()))))));

--
-- Name: exercise_guide_content Users can view guide content for visible exercises; Type: POLICY; Schema: public; Owner: -
--

CREATE POLICY "Users can view guide content for visible exercises" ON public.exercise_guide_content FOR SELECT USING ((EXISTS ( SELECT 1
   FROM public.exercises e
  WHERE ((e.id = exercise_guide_content.exercise_id) AND ((e.user_id IS NULL) OR (e.user_id = auth.uid()))))));

--
-- Name: exercise_media Users can view media for visible exercises; Type: POLICY; Schema: public; Owner: -
--

CREATE POLICY "Users can view media for visible exercises" ON public.exercise_media FOR SELECT USING ((EXISTS ( SELECT 1
   FROM public.exercises e
  WHERE ((e.id = exercise_media.exercise_id) AND ((e.user_id IS NULL) OR (e.user_id = auth.uid()))))));

--
-- Name: exercises Users can view own + shared exercises; Type: POLICY; Schema: public; Owner: -
--

CREATE POLICY "Users can view own + shared exercises" ON public.exercises FOR SELECT USING (((user_id IS NULL) OR (auth.uid() = user_id)));

--
-- Name: food_items Users can view own + shared food items; Type: POLICY; Schema: public; Owner: -
--

CREATE POLICY "Users can view own + shared food items" ON public.food_items FOR SELECT USING (((user_id IS NULL) OR (auth.uid() = user_id)));

--
-- Name: ai_credit_ledger Users can view own ai credit ledger; Type: POLICY; Schema: public; Owner: -
--

CREATE POLICY "Users can view own ai credit ledger" ON public.ai_credit_ledger FOR SELECT USING ((auth.uid() = user_id));

--
-- Name: ai_credit_reservations Users can view own ai credit reservations; Type: POLICY; Schema: public; Owner: -
--

CREATE POLICY "Users can view own ai credit reservations" ON public.ai_credit_reservations FOR SELECT USING ((auth.uid() = user_id));

--
-- Name: ai_credits Users can view own ai credits; Type: POLICY; Schema: public; Owner: -
--

CREATE POLICY "Users can view own ai credits" ON public.ai_credits FOR SELECT USING ((auth.uid() = user_id));

--
-- Name: ai_usage Users can view own ai usage; Type: POLICY; Schema: public; Owner: -
--

CREATE POLICY "Users can view own ai usage" ON public.ai_usage FOR SELECT USING ((auth.uid() = user_id));

--
-- Name: awards Users can view own awards; Type: POLICY; Schema: public; Owner: -
--

CREATE POLICY "Users can view own awards" ON public.awards FOR SELECT USING ((auth.uid() = user_id));

--
-- Name: weekly_challenges Users can view own challenges; Type: POLICY; Schema: public; Owner: -
--

CREATE POLICY "Users can view own challenges" ON public.weekly_challenges FOR SELECT USING ((auth.uid() = user_id));

--
-- Name: coach_memory Users can view own coach memory; Type: POLICY; Schema: public; Owner: -
--

CREATE POLICY "Users can view own coach memory" ON public.coach_memory FOR SELECT USING ((auth.uid() = user_id));

--
-- Name: entitlements Users can view own entitlement; Type: POLICY; Schema: public; Owner: -
--

CREATE POLICY "Users can view own entitlement" ON public.entitlements FOR SELECT USING ((auth.uid() = user_id));

--
-- Name: mascot_inventory Users can view own mascot inventory; Type: POLICY; Schema: public; Owner: -
--

CREATE POLICY "Users can view own mascot inventory" ON public.mascot_inventory FOR SELECT USING ((auth.uid() = user_id));

--
-- Name: mascot_transactions Users can view own mascot transactions; Type: POLICY; Schema: public; Owner: -
--

CREATE POLICY "Users can view own mascot transactions" ON public.mascot_transactions FOR SELECT USING ((auth.uid() = user_id));

--
-- Name: profiles Users can view own profile; Type: POLICY; Schema: public; Owner: -
--

CREATE POLICY "Users can view own profile" ON public.profiles FOR SELECT USING ((auth.uid() = user_id));

--
-- Name: community_comments Users comment on visible posts; Type: POLICY; Schema: public; Owner: -
--

CREATE POLICY "Users comment on visible posts" ON public.community_comments FOR INSERT TO authenticated WITH CHECK (((auth.uid() = author_id) AND (EXISTS ( SELECT 1
   FROM public.community_posts p
  WHERE (p.id = community_comments.post_id)))));

--
-- Name: community_profiles Users create their own community profile; Type: POLICY; Schema: public; Owner: -
--

CREATE POLICY "Users create their own community profile" ON public.community_profiles FOR INSERT TO authenticated WITH CHECK ((auth.uid() = user_id));

--
-- Name: community_settings Users create their own community settings; Type: POLICY; Schema: public; Owner: -
--

CREATE POLICY "Users create their own community settings" ON public.community_settings FOR INSERT TO authenticated WITH CHECK ((auth.uid() = user_id));

--
-- Name: community_profiles Users edit their own community profile; Type: POLICY; Schema: public; Owner: -
--

CREATE POLICY "Users edit their own community profile" ON public.community_profiles FOR UPDATE TO authenticated USING ((auth.uid() = user_id)) WITH CHECK ((auth.uid() = user_id));

--
-- Name: community_settings Users edit their own community settings; Type: POLICY; Schema: public; Owner: -
--

CREATE POLICY "Users edit their own community settings" ON public.community_settings FOR UPDATE TO authenticated USING ((auth.uid() = user_id)) WITH CHECK ((auth.uid() = user_id));

--
-- Name: community_reports Users file reports; Type: POLICY; Schema: public; Owner: -
--

CREATE POLICY "Users file reports" ON public.community_reports FOR INSERT TO authenticated WITH CHECK (((auth.uid() = reporter_id) AND (status = 'open'::text)));

--
-- Name: community_follows Users follow for themselves; Type: POLICY; Schema: public; Owner: -
--

CREATE POLICY "Users follow for themselves" ON public.community_follows FOR INSERT TO authenticated WITH CHECK (((auth.uid() = follower_id) AND (NOT public.community_blocked_between(follower_id, followee_id))));

--
-- Name: community_post_hides Users hide posts for themselves; Type: POLICY; Schema: public; Owner: -
--

CREATE POLICY "Users hide posts for themselves" ON public.community_post_hides FOR INSERT TO authenticated WITH CHECK ((auth.uid() = user_id));

--
-- Name: community_challenge_members Users join open challenges; Type: POLICY; Schema: public; Owner: -
--

CREATE POLICY "Users join open challenges" ON public.community_challenge_members FOR INSERT TO authenticated WITH CHECK (((auth.uid() = user_id) AND (claimed_at IS NULL) AND (EXISTS ( SELECT 1
   FROM public.community_challenges c
  WHERE ((c.id = community_challenge_members.challenge_id) AND (c.ends_on >= CURRENT_DATE))))));

--
-- Name: community_challenge_members Users leave unclaimed challenges; Type: POLICY; Schema: public; Owner: -
--

CREATE POLICY "Users leave unclaimed challenges" ON public.community_challenge_members FOR DELETE TO authenticated USING (((auth.uid() = user_id) AND (claimed_at IS NULL)));

--
-- Name: community_likes Users like visible posts; Type: POLICY; Schema: public; Owner: -
--

CREATE POLICY "Users like visible posts" ON public.community_likes FOR INSERT TO authenticated WITH CHECK (((auth.uid() = user_id) AND (EXISTS ( SELECT 1
   FROM public.community_posts p
  WHERE (p.id = community_likes.post_id)))));

--
-- Name: community_mutes Users mute for themselves; Type: POLICY; Schema: public; Owner: -
--

CREATE POLICY "Users mute for themselves" ON public.community_mutes FOR INSERT TO authenticated WITH CHECK (((auth.uid() = user_id) AND (until <= (now() + '31 days'::interval))));

--
-- Name: community_settings Users read their own community settings; Type: POLICY; Schema: public; Owner: -
--

CREATE POLICY "Users read their own community settings" ON public.community_settings FOR SELECT TO authenticated USING ((auth.uid() = user_id));

--
-- Name: community_notifications Users read their own notifications; Type: POLICY; Schema: public; Owner: -
--

CREATE POLICY "Users read their own notifications" ON public.community_notifications FOR SELECT TO authenticated USING (((auth.uid() = user_id) AND (NOT public.community_blocked_between(user_id, actor_id))));

--
-- Name: app_roles Users read their own role; Type: POLICY; Schema: public; Owner: -
--

CREATE POLICY "Users read their own role" ON public.app_roles FOR SELECT TO authenticated USING ((auth.uid() = user_id));

--
-- Name: community_saves Users save visible posts; Type: POLICY; Schema: public; Owner: -
--

CREATE POLICY "Users save visible posts" ON public.community_saves FOR INSERT TO authenticated WITH CHECK (((auth.uid() = user_id) AND (EXISTS ( SELECT 1
   FROM public.community_posts p
  WHERE (p.id = community_saves.post_id)))));

--
-- Name: community_blocks Users see their own blocks; Type: POLICY; Schema: public; Owner: -
--

CREATE POLICY "Users see their own blocks" ON public.community_blocks FOR SELECT TO authenticated USING ((auth.uid() = blocker_id));

--
-- Name: community_likes Users see their own likes; Type: POLICY; Schema: public; Owner: -
--

CREATE POLICY "Users see their own likes" ON public.community_likes FOR SELECT TO authenticated USING ((auth.uid() = user_id));

--
-- Name: community_challenge_members Users see their own memberships; Type: POLICY; Schema: public; Owner: -
--

CREATE POLICY "Users see their own memberships" ON public.community_challenge_members FOR SELECT TO authenticated USING ((auth.uid() = user_id));

--
-- Name: community_mutes Users see their own mutes; Type: POLICY; Schema: public; Owner: -
--

CREATE POLICY "Users see their own mutes" ON public.community_mutes FOR SELECT TO authenticated USING ((auth.uid() = user_id));

--
-- Name: community_post_hides Users see their own post hides; Type: POLICY; Schema: public; Owner: -
--

CREATE POLICY "Users see their own post hides" ON public.community_post_hides FOR SELECT TO authenticated USING ((auth.uid() = user_id));

--
-- Name: community_reports Users see their own reports; Type: POLICY; Schema: public; Owner: -
--

CREATE POLICY "Users see their own reports" ON public.community_reports FOR SELECT TO authenticated USING ((auth.uid() = reporter_id));

--
-- Name: community_restrictions Users see their own restriction; Type: POLICY; Schema: public; Owner: -
--

CREATE POLICY "Users see their own restriction" ON public.community_restrictions FOR SELECT TO authenticated USING ((auth.uid() = user_id));

--
-- Name: community_saves Users see their own saves; Type: POLICY; Schema: public; Owner: -
--

CREATE POLICY "Users see their own saves" ON public.community_saves FOR SELECT TO authenticated USING ((auth.uid() = user_id));

--
-- Name: community_post_tries Users see their own tries; Type: POLICY; Schema: public; Owner: -
--

CREATE POLICY "Users see their own tries" ON public.community_post_tries FOR SELECT TO authenticated USING ((auth.uid() = user_id));

--
-- Name: community_post_tries Users try visible workout posts; Type: POLICY; Schema: public; Owner: -
--

CREATE POLICY "Users try visible workout posts" ON public.community_post_tries FOR INSERT TO authenticated WITH CHECK (((auth.uid() = user_id) AND (EXISTS ( SELECT 1
   FROM public.community_posts p
  WHERE ((p.id = community_post_tries.post_id) AND (p.kind = 'workout'::text))))));

--
-- Name: community_blocks Users unblock for themselves; Type: POLICY; Schema: public; Owner: -
--

CREATE POLICY "Users unblock for themselves" ON public.community_blocks FOR DELETE TO authenticated USING ((auth.uid() = blocker_id));

--
-- Name: community_follows Users unfollow for themselves; Type: POLICY; Schema: public; Owner: -
--

CREATE POLICY "Users unfollow for themselves" ON public.community_follows FOR DELETE TO authenticated USING ((auth.uid() = follower_id));

--
-- Name: community_post_hides Users unhide posts for themselves; Type: POLICY; Schema: public; Owner: -
--

CREATE POLICY "Users unhide posts for themselves" ON public.community_post_hides FOR DELETE TO authenticated USING ((auth.uid() = user_id));

--
-- Name: community_likes Users unlike; Type: POLICY; Schema: public; Owner: -
--

CREATE POLICY "Users unlike" ON public.community_likes FOR DELETE TO authenticated USING ((auth.uid() = user_id));

--
-- Name: community_mutes Users unmute for themselves; Type: POLICY; Schema: public; Owner: -
--

CREATE POLICY "Users unmute for themselves" ON public.community_mutes FOR DELETE TO authenticated USING ((auth.uid() = user_id));

--
-- Name: community_saves Users unsave; Type: POLICY; Schema: public; Owner: -
--

CREATE POLICY "Users unsave" ON public.community_saves FOR DELETE TO authenticated USING ((auth.uid() = user_id));

--
-- Name: community_posts Viewers do not see posts they hid or authors they muted; Type: POLICY; Schema: public; Owner: -
--

CREATE POLICY "Viewers do not see posts they hid or authors they muted" ON public.community_posts AS RESTRICTIVE FOR SELECT TO authenticated USING (((author_id = auth.uid()) OR ((NOT (EXISTS ( SELECT 1
   FROM public.community_post_hides h
  WHERE ((h.user_id = auth.uid()) AND (h.post_id = community_posts.id))))) AND (NOT (EXISTS ( SELECT 1
   FROM public.community_mutes m
  WHERE ((m.user_id = auth.uid()) AND (m.muted_id = community_posts.author_id) AND (m.until > now()))))))));

--
-- Name: ai_admin_refunds; Type: ROW SECURITY; Schema: public; Owner: -
--

ALTER TABLE public.ai_admin_refunds ENABLE ROW LEVEL SECURITY;

--
-- Name: ai_admin_usage_resets; Type: ROW SECURITY; Schema: public; Owner: -
--

ALTER TABLE public.ai_admin_usage_resets ENABLE ROW LEVEL SECURITY;

--
-- Name: ai_conversations; Type: ROW SECURITY; Schema: public; Owner: -
--

ALTER TABLE public.ai_conversations ENABLE ROW LEVEL SECURITY;

--
-- Name: ai_credit_ledger; Type: ROW SECURITY; Schema: public; Owner: -
--

ALTER TABLE public.ai_credit_ledger ENABLE ROW LEVEL SECURITY;

--
-- Name: ai_credit_movements; Type: ROW SECURITY; Schema: public; Owner: -
--

ALTER TABLE public.ai_credit_movements ENABLE ROW LEVEL SECURITY;

--
-- Name: ai_credit_provider_attempts; Type: ROW SECURITY; Schema: public; Owner: -
--

ALTER TABLE public.ai_credit_provider_attempts ENABLE ROW LEVEL SECURITY;

--
-- Name: ai_credit_reservations; Type: ROW SECURITY; Schema: public; Owner: -
--

ALTER TABLE public.ai_credit_reservations ENABLE ROW LEVEL SECURITY;

--
-- Name: ai_credits; Type: ROW SECURITY; Schema: public; Owner: -
--

ALTER TABLE public.ai_credits ENABLE ROW LEVEL SECURITY;

--
-- Name: ai_feature_switches; Type: ROW SECURITY; Schema: public; Owner: -
--

ALTER TABLE public.ai_feature_switches ENABLE ROW LEVEL SECURITY;

--
-- Name: ai_messages; Type: ROW SECURITY; Schema: public; Owner: -
--

ALTER TABLE public.ai_messages ENABLE ROW LEVEL SECURITY;

--
-- Name: ai_operation_results; Type: ROW SECURITY; Schema: public; Owner: -
--

ALTER TABLE public.ai_operation_results ENABLE ROW LEVEL SECURITY;

--
-- Name: ai_usage; Type: ROW SECURITY; Schema: public; Owner: -
--

ALTER TABLE public.ai_usage ENABLE ROW LEVEL SECURITY;

--
-- Name: app_feedback; Type: ROW SECURITY; Schema: public; Owner: -
--

ALTER TABLE public.app_feedback ENABLE ROW LEVEL SECURITY;

--
-- Name: app_roles; Type: ROW SECURITY; Schema: public; Owner: -
--

ALTER TABLE public.app_roles ENABLE ROW LEVEL SECURITY;

--
-- Name: awards; Type: ROW SECURITY; Schema: public; Owner: -
--

ALTER TABLE public.awards ENABLE ROW LEVEL SECURITY;

--
-- Name: biometric_samples; Type: ROW SECURITY; Schema: public; Owner: -
--

ALTER TABLE public.biometric_samples ENABLE ROW LEVEL SECURITY;

--
-- Name: body_checks; Type: ROW SECURITY; Schema: public; Owner: -
--

ALTER TABLE public.body_checks ENABLE ROW LEVEL SECURITY;

--
-- Name: body_measurements; Type: ROW SECURITY; Schema: public; Owner: -
--

ALTER TABLE public.body_measurements ENABLE ROW LEVEL SECURITY;

--
-- Name: coach_memory; Type: ROW SECURITY; Schema: public; Owner: -
--

ALTER TABLE public.coach_memory ENABLE ROW LEVEL SECURITY;

--
-- Name: community_art; Type: ROW SECURITY; Schema: public; Owner: -
--

ALTER TABLE public.community_art ENABLE ROW LEVEL SECURITY;

--
-- Name: community_blocks; Type: ROW SECURITY; Schema: public; Owner: -
--

ALTER TABLE public.community_blocks ENABLE ROW LEVEL SECURITY;

--
-- Name: community_challenge_members; Type: ROW SECURITY; Schema: public; Owner: -
--

ALTER TABLE public.community_challenge_members ENABLE ROW LEVEL SECURITY;

--
-- Name: community_challenges; Type: ROW SECURITY; Schema: public; Owner: -
--

ALTER TABLE public.community_challenges ENABLE ROW LEVEL SECURITY;

--
-- Name: community_comment_mentions; Type: ROW SECURITY; Schema: public; Owner: -
--

ALTER TABLE public.community_comment_mentions ENABLE ROW LEVEL SECURITY;

--
-- Name: community_comments; Type: ROW SECURITY; Schema: public; Owner: -
--

ALTER TABLE public.community_comments ENABLE ROW LEVEL SECURITY;

--
-- Name: community_follows; Type: ROW SECURITY; Schema: public; Owner: -
--

ALTER TABLE public.community_follows ENABLE ROW LEVEL SECURITY;

--
-- Name: community_likes; Type: ROW SECURITY; Schema: public; Owner: -
--

ALTER TABLE public.community_likes ENABLE ROW LEVEL SECURITY;

--
-- Name: community_mutes; Type: ROW SECURITY; Schema: public; Owner: -
--

ALTER TABLE public.community_mutes ENABLE ROW LEVEL SECURITY;

--
-- Name: community_notifications; Type: ROW SECURITY; Schema: public; Owner: -
--

ALTER TABLE public.community_notifications ENABLE ROW LEVEL SECURITY;

--
-- Name: community_post_hides; Type: ROW SECURITY; Schema: public; Owner: -
--

ALTER TABLE public.community_post_hides ENABLE ROW LEVEL SECURITY;

--
-- Name: community_post_tries; Type: ROW SECURITY; Schema: public; Owner: -
--

ALTER TABLE public.community_post_tries ENABLE ROW LEVEL SECURITY;

--
-- Name: community_posts; Type: ROW SECURITY; Schema: public; Owner: -
--

ALTER TABLE public.community_posts ENABLE ROW LEVEL SECURITY;

--
-- Name: community_profiles; Type: ROW SECURITY; Schema: public; Owner: -
--

ALTER TABLE public.community_profiles ENABLE ROW LEVEL SECURITY;

--
-- Name: community_reports; Type: ROW SECURITY; Schema: public; Owner: -
--

ALTER TABLE public.community_reports ENABLE ROW LEVEL SECURITY;

--
-- Name: community_restrictions; Type: ROW SECURITY; Schema: public; Owner: -
--

ALTER TABLE public.community_restrictions ENABLE ROW LEVEL SECURITY;

--
-- Name: community_review_requests; Type: ROW SECURITY; Schema: public; Owner: -
--

ALTER TABLE public.community_review_requests ENABLE ROW LEVEL SECURITY;

--
-- Name: community_saves; Type: ROW SECURITY; Schema: public; Owner: -
--

ALTER TABLE public.community_saves ENABLE ROW LEVEL SECURITY;

--
-- Name: community_settings; Type: ROW SECURITY; Schema: public; Owner: -
--

ALTER TABLE public.community_settings ENABLE ROW LEVEL SECURITY;

--
-- Name: daily_logs; Type: ROW SECURITY; Schema: public; Owner: -
--

ALTER TABLE public.daily_logs ENABLE ROW LEVEL SECURITY;

--
-- Name: dm_messages; Type: ROW SECURITY; Schema: public; Owner: -
--

ALTER TABLE public.dm_messages ENABLE ROW LEVEL SECURITY;

--
-- Name: dm_threads; Type: ROW SECURITY; Schema: public; Owner: -
--

ALTER TABLE public.dm_threads ENABLE ROW LEVEL SECURITY;

--
-- Name: edge_rate_limit_buckets; Type: ROW SECURITY; Schema: public; Owner: -
--

ALTER TABLE public.edge_rate_limit_buckets ENABLE ROW LEVEL SECURITY;

--
-- Name: entitlements; Type: ROW SECURITY; Schema: public; Owner: -
--

ALTER TABLE public.entitlements ENABLE ROW LEVEL SECURITY;

--
-- Name: exercise_favorites; Type: ROW SECURITY; Schema: public; Owner: -
--

ALTER TABLE public.exercise_favorites ENABLE ROW LEVEL SECURITY;

--
-- Name: exercise_favorites exercise_favorites_insert_own; Type: POLICY; Schema: public; Owner: -
--

CREATE POLICY exercise_favorites_insert_own ON public.exercise_favorites FOR INSERT WITH CHECK ((auth.uid() = user_id));

--
-- Name: exercise_favorites exercise_favorites_select_own; Type: POLICY; Schema: public; Owner: -
--

CREATE POLICY exercise_favorites_select_own ON public.exercise_favorites FOR SELECT USING ((auth.uid() = user_id));

--
-- Name: exercise_favorites exercise_favorites_update_own; Type: POLICY; Schema: public; Owner: -
--

CREATE POLICY exercise_favorites_update_own ON public.exercise_favorites FOR UPDATE USING ((auth.uid() = user_id)) WITH CHECK ((auth.uid() = user_id));

--
-- Name: exercise_guide_content; Type: ROW SECURITY; Schema: public; Owner: -
--

ALTER TABLE public.exercise_guide_content ENABLE ROW LEVEL SECURITY;

--
-- Name: exercise_media; Type: ROW SECURITY; Schema: public; Owner: -
--

ALTER TABLE public.exercise_media ENABLE ROW LEVEL SECURITY;

--
-- Name: exercise_media_content; Type: ROW SECURITY; Schema: public; Owner: -
--

ALTER TABLE public.exercise_media_content ENABLE ROW LEVEL SECURITY;

--
-- Name: exercises; Type: ROW SECURITY; Schema: public; Owner: -
--

ALTER TABLE public.exercises ENABLE ROW LEVEL SECURITY;

--
-- Name: food_items; Type: ROW SECURITY; Schema: public; Owner: -
--

ALTER TABLE public.food_items ENABLE ROW LEVEL SECURITY;

--
-- Name: grocery_items; Type: ROW SECURITY; Schema: public; Owner: -
--

ALTER TABLE public.grocery_items ENABLE ROW LEVEL SECURITY;

--
-- Name: habit_nudges; Type: ROW SECURITY; Schema: public; Owner: -
--

ALTER TABLE public.habit_nudges ENABLE ROW LEVEL SECURITY;

--
-- Name: koa_pause_log; Type: ROW SECURITY; Schema: public; Owner: -
--

ALTER TABLE public.koa_pause_log ENABLE ROW LEVEL SECURITY;

--
-- Name: koa_pause_log koa_pause_log_insert_own; Type: POLICY; Schema: public; Owner: -
--

CREATE POLICY koa_pause_log_insert_own ON public.koa_pause_log FOR INSERT WITH CHECK ((auth.uid() = user_id));

--
-- Name: koa_pause_log koa_pause_log_select_own; Type: POLICY; Schema: public; Owner: -
--

CREATE POLICY koa_pause_log_select_own ON public.koa_pause_log FOR SELECT USING ((auth.uid() = user_id));

--
-- Name: koa_pause_log koa_pause_log_update_own; Type: POLICY; Schema: public; Owner: -
--

CREATE POLICY koa_pause_log_update_own ON public.koa_pause_log FOR UPDATE USING ((auth.uid() = user_id)) WITH CHECK ((auth.uid() = user_id));

--
-- Name: koa_pauses; Type: ROW SECURITY; Schema: public; Owner: -
--

ALTER TABLE public.koa_pauses ENABLE ROW LEVEL SECURITY;

--
-- Name: koa_pauses koa_pauses_delete_own; Type: POLICY; Schema: public; Owner: -
--

CREATE POLICY koa_pauses_delete_own ON public.koa_pauses FOR DELETE USING ((auth.uid() = user_id));

--
-- Name: koa_pauses koa_pauses_insert_own; Type: POLICY; Schema: public; Owner: -
--

CREATE POLICY koa_pauses_insert_own ON public.koa_pauses FOR INSERT WITH CHECK ((auth.uid() = user_id));

--
-- Name: koa_pauses koa_pauses_select_own; Type: POLICY; Schema: public; Owner: -
--

CREATE POLICY koa_pauses_select_own ON public.koa_pauses FOR SELECT USING ((auth.uid() = user_id));

--
-- Name: koa_pauses koa_pauses_update_own; Type: POLICY; Schema: public; Owner: -
--

CREATE POLICY koa_pauses_update_own ON public.koa_pauses FOR UPDATE USING ((auth.uid() = user_id)) WITH CHECK ((auth.uid() = user_id));

--
-- Name: mascot_inventory; Type: ROW SECURITY; Schema: public; Owner: -
--

ALTER TABLE public.mascot_inventory ENABLE ROW LEVEL SECURITY;

--
-- Name: mascot_transactions; Type: ROW SECURITY; Schema: public; Owner: -
--

ALTER TABLE public.mascot_transactions ENABLE ROW LEVEL SECURITY;

--
-- Name: meal_entries; Type: ROW SECURITY; Schema: public; Owner: -
--

ALTER TABLE public.meal_entries ENABLE ROW LEVEL SECURITY;

--
-- Name: meal_entry_items; Type: ROW SECURITY; Schema: public; Owner: -
--

ALTER TABLE public.meal_entry_items ENABLE ROW LEVEL SECURITY;

--
-- Name: meal_plan_items; Type: ROW SECURITY; Schema: public; Owner: -
--

ALTER TABLE public.meal_plan_items ENABLE ROW LEVEL SECURITY;

--
-- Name: meal_plans; Type: ROW SECURITY; Schema: public; Owner: -
--

ALTER TABLE public.meal_plans ENABLE ROW LEVEL SECURITY;

--
-- Name: moderation_audit_log; Type: ROW SECURITY; Schema: public; Owner: -
--

ALTER TABLE public.moderation_audit_log ENABLE ROW LEVEL SECURITY;

--
-- Name: plan_day_overrides; Type: ROW SECURITY; Schema: public; Owner: -
--

ALTER TABLE public.plan_day_overrides ENABLE ROW LEVEL SECURITY;

--
-- Name: profiles; Type: ROW SECURITY; Schema: public; Owner: -
--

ALTER TABLE public.profiles ENABLE ROW LEVEL SECURITY;

--
-- Name: progress_photos; Type: ROW SECURITY; Schema: public; Owner: -
--

ALTER TABLE public.progress_photos ENABLE ROW LEVEL SECURITY;

--
-- Name: reward_prices; Type: ROW SECURITY; Schema: public; Owner: -
--

ALTER TABLE public.reward_prices ENABLE ROW LEVEL SECURITY;

--
-- Name: routine_days; Type: ROW SECURITY; Schema: public; Owner: -
--

ALTER TABLE public.routine_days ENABLE ROW LEVEL SECURITY;

--
-- Name: scan_history; Type: ROW SECURITY; Schema: public; Owner: -
--

ALTER TABLE public.scan_history ENABLE ROW LEVEL SECURITY;

--
-- Name: shop_prices; Type: ROW SECURITY; Schema: public; Owner: -
--

ALTER TABLE public.shop_prices ENABLE ROW LEVEL SECURITY;

--
-- Name: sleep_logs; Type: ROW SECURITY; Schema: public; Owner: -
--

ALTER TABLE public.sleep_logs ENABLE ROW LEVEL SECURITY;

--
-- Name: streak_freezes streak freezes readable by owner; Type: POLICY; Schema: public; Owner: -
--

CREATE POLICY "streak freezes readable by owner" ON public.streak_freezes FOR SELECT USING ((auth.uid() = user_id));

--
-- Name: streak_freezes; Type: ROW SECURITY; Schema: public; Owner: -
--

ALTER TABLE public.streak_freezes ENABLE ROW LEVEL SECURITY;

--
-- Name: supplement_intake_logs; Type: ROW SECURITY; Schema: public; Owner: -
--

ALTER TABLE public.supplement_intake_logs ENABLE ROW LEVEL SECURITY;

--
-- Name: supplements; Type: ROW SECURITY; Schema: public; Owner: -
--

ALTER TABLE public.supplements ENABLE ROW LEVEL SECURITY;

--
-- Name: usda_food_cache; Type: ROW SECURITY; Schema: public; Owner: -
--

ALTER TABLE public.usda_food_cache ENABLE ROW LEVEL SECURITY;

--
-- Name: water_logs; Type: ROW SECURITY; Schema: public; Owner: -
--

ALTER TABLE public.water_logs ENABLE ROW LEVEL SECURITY;

--
-- Name: wearable_sources; Type: ROW SECURITY; Schema: public; Owner: -
--

ALTER TABLE public.wearable_sources ENABLE ROW LEVEL SECURITY;

--
-- Name: weekly_challenges; Type: ROW SECURITY; Schema: public; Owner: -
--

ALTER TABLE public.weekly_challenges ENABLE ROW LEVEL SECURITY;

--
-- Name: weekly_reviews; Type: ROW SECURITY; Schema: public; Owner: -
--

ALTER TABLE public.weekly_reviews ENABLE ROW LEVEL SECURITY;

--
-- Name: weight_logs; Type: ROW SECURITY; Schema: public; Owner: -
--

ALTER TABLE public.weight_logs ENABLE ROW LEVEL SECURITY;

--
-- Name: workout_sessions; Type: ROW SECURITY; Schema: public; Owner: -
--

ALTER TABLE public.workout_sessions ENABLE ROW LEVEL SECURITY;

--
-- Name: workout_templates; Type: ROW SECURITY; Schema: public; Owner: -
--

ALTER TABLE public.workout_templates ENABLE ROW LEVEL SECURITY;

--
-- PostgreSQL database dump complete
--

