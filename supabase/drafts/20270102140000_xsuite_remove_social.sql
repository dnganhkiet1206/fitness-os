-- ════════════════════════════════════════════════════════════════════════════
-- DRAFT, NOT APPLIED. Removes the social feature (feed, messages, challenges,
-- moderation) from the database. DELETES DATA FOR GOOD: 21 tables, 75 functions.
--
-- It lives in `supabase/drafts/` so that `supabase db push` cannot run it by
-- accident. Steps to apply it, and the backup to take first: `README.md` here.
--
-- Kept: `app_roles`, `moderation_audit_log` (append-only, old rows stay),
-- `moderation_require` / `moderation_log` / `moderation_audit_immutable`
-- (feedback inbox and AI admin tools use them), all `mascot_transactions`
-- (coins earned from a past challenge stay in the wallet), and saved workouts of
-- type `community`.
-- `admin_users`, `admin_user` and `admin_audit` read names from `profiles`
-- instead of `community_profiles`; the keys the app reads keep their names.
-- No CASCADE anywhere: an object this file does not know about stops it, and the
-- drops are one block, so it removes everything or nothing.
--
-- BẢN NHÁP, CHƯA CHẠY. Gỡ Cộng đồng khỏi database (Kiệt 02/01/2027: "phần nào
-- gỡ thì gỡ cả code luôn"). XOÁ VĨNH VIỄN dữ liệu. Không dùng CASCADE: còn thứ gì
-- lạ bám vào thì dừng, không xoá gì.
-- ════════════════════════════════════════════════════════════════════════════

/* ── 1. ba hàm quản trị: đọc tên từ `profiles` ── */
CREATE OR REPLACE FUNCTION public.admin_audit(p_limit integer DEFAULT 100, p_before bigint DEFAULT NULL, p_action text DEFAULT NULL)
RETURNS jsonb
LANGUAGE plpgsql
STABLE SECURITY DEFINER
SET search_path = public
AS $$
DECLARE
  v_actor uuid := public.moderation_require(true);
BEGIN
  RETURN coalesce((
    SELECT jsonb_agg(jsonb_build_object(
      'id', a.id, 'action', a.action, 'target_type', a.target_type, 'target_id', a.target_id, 'reason', a.reason,
      'metadata', a.metadata, 'actor_role', a.actor_role, 'created_at', a.created_at,
      -- Không có hồ sơ vẫn trả id: `null` nghĩa là hệ thống.
      'actor', CASE WHEN a.actor_id IS NOT NULL THEN jsonb_build_object('user_id', a.actor_id,
                 'display_name', (SELECT pr.name FROM profiles pr WHERE pr.user_id = a.actor_id)) END)
      ORDER BY a.id DESC)
    FROM (SELECT * FROM moderation_audit_log
           WHERE (p_before IS NULL OR id < p_before) AND (p_action IS NULL OR action = p_action)
           ORDER BY id DESC LIMIT greatest(1, least(coalesce(p_limit, 100), 500))) a), '[]'::jsonb);
END;
$$;

CREATE OR REPLACE FUNCTION public.admin_user(p_user uuid)
RETURNS jsonb
LANGUAGE plpgsql
STABLE SECURITY DEFINER
SET search_path = public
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
    'profile', (SELECT jsonb_build_object('display_name', pr.name) FROM profiles pr WHERE pr.user_id = p_user),
    'history', coalesce((SELECT jsonb_agg(jsonb_build_object('id', a.id, 'action', a.action, 'reason', a.reason,
               'target_type', a.target_type, 'target_id', a.target_id, 'created_at', a.created_at) ORDER BY a.id DESC)
             FROM moderation_audit_log a
             WHERE a.target_type = 'user' AND a.target_id = p_user), '[]'::jsonb)
  );
END;
$$;

CREATE OR REPLACE FUNCTION public.admin_users(p_query text DEFAULT '', p_limit integer DEFAULT 50)
RETURNS jsonb
LANGUAGE plpgsql
STABLE SECURITY DEFINER
SET search_path = public
AS $$
DECLARE
  v_actor uuid := public.moderation_require(true);
  q text := '%' || replace(replace(replace(coalesce(btrim(p_query), ''), '\', '\\'), '%', '\%'), '_', '\_') || '%';
BEGIN
  RETURN coalesce((
    SELECT jsonb_agg(jsonb_build_object(
             'user_id', s.id, 'email', s.email, 'display_name', s.name, 'role', public.app_role_of(s.id))
             ORDER BY lower(nullif(btrim(s.name), '')) NULLS LAST, s.email, s.id)
    FROM (
      SELECT u.id, to_jsonb(u)->>'email' AS email, pr.name
      FROM auth.users u
      LEFT JOIN profiles pr ON pr.user_id = u.id
      WHERE q = '%%'
         OR pr.name ILIKE q OR (to_jsonb(u)->>'email') ILIKE q OR u.id::text = btrim(p_query)
      ORDER BY lower(nullif(btrim(pr.name), '')) NULLS LAST, 2, u.id
      LIMIT greatest(1, least(coalesce(p_limit, 50), 200))
    ) s), '[]'::jsonb);
END;
$$;

/* ── 2. xoá: một khối, hoặc xong hết hoặc không đổi gì ── */
DO $$
BEGIN
  -- Chờ khoá quá 5 giây thì thôi: không để một buổi tập đang lưu phải đứng đợi.
  PERFORM set_config('lock_timeout', '5s', true);

  -- Trigger duy nhất của Cộng đồng nằm trên bảng lõi. Sót nó là lưu buổi tập hỏng.
  DROP TRIGGER workout_sessions_challenge_milestone ON public.workout_sessions;

  -- Trả về kiểu dòng của `dm_messages` nên phải đi trước bảng.
  DROP FUNCTION public.dm_send(uuid,text,jsonb);

  DROP TABLE
    public.community_art,
    public.community_blocks,
    public.community_challenge_members,
    public.community_challenges,
    public.community_comment_mentions,
    public.community_comments,
    public.community_follows,
    public.community_likes,
    public.community_mutes,
    public.community_notifications,
    public.community_post_hides,
    public.community_post_tries,
    public.community_posts,
    public.community_profiles,
    public.community_reports,
    public.community_restrictions,
    public.community_review_requests,
    public.community_saves,
    public.community_settings,
    public.dm_messages,
    public.dm_threads;

  DROP FUNCTION
    public.admin_add_art(text,text,text[],text,text,text,integer),
    public.admin_art(),
    public.admin_set_art_active(uuid,boolean,text),
    public.claim_community_challenge(uuid,integer),
    public.community_appeal(uuid,uuid,text),
    public.community_art_usable(uuid,text),
    public.community_blocked_between(uuid,uuid),
    public.community_blocked_with(uuid),
    public.community_blocks_unfollow(),
    public.community_challenge_history(),
    public.community_challenge_progress(uuid,uuid,integer),
    public.community_challenges_overview(integer),
    public.community_comment_count_bump(),
    public.community_comment_thread(),
    public.community_count_bump(),
    public.community_find_posts(text),
    public.community_find_recipes(text),
    public.community_fold(text),
    public.community_follow_suggestions(),
    public.community_mark_notifications_read(),
    public.community_my_hidden_reasons(),
    public.community_my_reports(),
    public.community_notify(),
    public.community_notify_filter(),
    public.community_notify_milestone(),
    public.community_notify_more(),
    public.community_notify_thread(),
    public.community_post_readable_by(uuid,uuid),
    public.community_posting_guard(),
    public.community_posts_art_check(),
    public.community_profiles_guard(),
    public.community_report_target_readable(uuid,uuid,uuid),
    public.community_reporter_eligible(uuid),
    public.community_reports_autohide(),
    public.community_reports_guard(),
    public.community_reports_hide_for_reporter(),
    public.community_request_review(uuid,uuid),
    public.community_search_profiles(text),
    public.community_set_comments_off(uuid,boolean),
    public.community_try_count_bump(),
    public.community_unnotify(),
    public.community_useful_bump(),
    public.community_user_badges(uuid),
    public.community_user_stats(uuid),
    public.dm_can_message(uuid,uuid),
    public.dm_inbox(),
    public.dm_mark_read(uuid),
    public.dm_messages_workout_guard(),
    public.dm_open(uuid),
    public.dm_threads_last_text_cap(),
    public.mod_appeals(text,integer),
    public.mod_dashboard(),
    public.mod_decide_appeal(uuid,boolean,text),
    public.mod_dismiss(text,uuid,text),
    public.mod_hide(text,uuid,text),
    public.mod_remove(text,uuid,text),
    public.mod_reports(text,integer),
    public.mod_restore(text,uuid,text),
    public.mod_restrict(uuid,integer,text),
    public.mod_target(text,uuid),
    public.mod_unrestrict(uuid,text),
    public.mod_user_restriction(uuid),
    public.moderation_apply(text,uuid,boolean,uuid),
    public.moderation_close_appeals(text,uuid,text[],text,uuid),
    public.moderation_close_reports(text,uuid,text),
    public.moderation_lock_target(text,uuid),
    public.moderation_notify(uuid,text,uuid,text,text),
    public.moderation_open_reporters(text,uuid),
    public.share_progress(integer,boolean,boolean,uuid,text,text),
    public.share_progress_with_art(integer,boolean,boolean,uuid,text,text,uuid),
    public.share_recipe(uuid,text,text,text),
    public.share_recipe_with_art(uuid,text,text,text,uuid),
    public.share_workout(uuid,text,text,integer),
    public.share_workout_with_art(uuid,text,text,integer,uuid);
END
$$;
