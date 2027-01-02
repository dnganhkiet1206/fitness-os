-- Two changes to the Koa coin economy and account lifecycle (Kiệt 02/01/2027).
--
-- 1. The 800-coin daily ceiling of `claim_quest_reward` now buckets a daily
--    quest by the DATE IN ITS KEY (`d:YYYY-MM-DD:<quest>`, the user's own
--    calendar day), not by the UTC day the claim reached the server. Before,
--    a user at UTC+7 who finished quests between 00:00 and 07:00 local time
--    shared one "day" with the previous evening's quests. Every other key
--    (`ch:`, `set:`, `welcome`, …) still counts on the UTC day it was claimed,
--    and both kinds count against each other on that day, as before.
--
-- 2. Deleting an account and signing up again with the same sign-in no longer
--    hands out a second welcome bonus or a fresh day of free AI calls. When an
--    account is deleted, `delete-account` calls `record_deleted_identity`,
--    which keeps a one-way SHA-256 of each sign-in identity (Apple: provider +
--    subject; email: the lower-cased address) for 30 days, with that day's AI
--    usage counts. No name, email or id is kept in clear. A new identity whose
--    hash matches is marked in `account_reentries`: its `welcome` claim returns
--    0 (the app reads 0 as "already claimed") and today's AI usage carries over.
--    Matching never blocks a sign-up: any error in the trigger is swallowed.
--
-- Tiếng Việt: (1) trần xu ngày của nhiệm vụ ngày tính theo ngày ghi trong khoá
-- (ngày ở máy người dùng), không theo ngày UTC. (2) Xoá rồi tạo lại bằng cùng
-- Apple ID / email trong 30 ngày: không nhận lại 300 xu chào mừng, lượt AI hôm
-- nay không được làm mới. Chỉ giữ dấu băm một chiều, 30 ngày.

-- ── 1. ngày thưởng ──

-- The calendar day a reward row counts toward: the key's own date for a daily
-- quest, the UTC day of the claim for anything else.
CREATE OR REPLACE FUNCTION public.reward_day(p_ref_key TEXT, p_at TIMESTAMPTZ)
RETURNS DATE
LANGUAGE sql
IMMUTABLE
SET search_path = public
AS $$
  SELECT CASE
    WHEN p_ref_key ~ '^d:\d{4}-\d{2}-\d{2}:' THEN substr(p_ref_key, 3, 10)::date
    ELSE (p_at AT TIME ZONE 'UTC')::date
  END;
$$;

REVOKE ALL ON FUNCTION public.reward_day(TEXT, TIMESTAMPTZ) FROM PUBLIC, anon, authenticated;
GRANT EXECUTE ON FUNCTION public.reward_day(TEXT, TIMESTAMPTZ) TO service_role;

-- ── 2. tạo lại tài khoản ──

CREATE TABLE IF NOT EXISTS public.deleted_identity_hashes (
  identity_hash TEXT PRIMARY KEY CHECK (identity_hash ~ '^[0-9a-f]{64}$'),
  deleted_at TIMESTAMPTZ NOT NULL DEFAULT now(),
  ai_day DATE NOT NULL,
  ai_usage JSONB NOT NULL DEFAULT '{}'::jsonb
);
ALTER TABLE public.deleted_identity_hashes ENABLE ROW LEVEL SECURITY;
REVOKE ALL ON TABLE public.deleted_identity_hashes FROM PUBLIC, anon, authenticated;
GRANT SELECT, INSERT, UPDATE, DELETE ON TABLE public.deleted_identity_hashes TO service_role;

CREATE TABLE IF NOT EXISTS public.account_reentries (
  user_id UUID PRIMARY KEY REFERENCES auth.users(id) ON DELETE CASCADE,
  matched_at TIMESTAMPTZ NOT NULL DEFAULT now()
);
ALTER TABLE public.account_reentries ENABLE ROW LEVEL SECURITY;
-- Không policy nào cho client (như apple_transaction_ownership): chỉ trigger / RPC.
REVOKE ALL ON TABLE public.account_reentries FROM PUBLIC, anon, authenticated;
GRANT SELECT, INSERT, UPDATE, DELETE ON TABLE public.account_reentries TO service_role;

-- One-way key of a sign-in identity. Email identities use the address (their
-- provider id is the account id, which changes on re-signup); others use
-- provider + the provider's stable subject.
CREATE OR REPLACE FUNCTION public.identity_hash(p_provider TEXT, p_provider_id TEXT, p_identity JSONB)
RETURNS TEXT
LANGUAGE sql
IMMUTABLE
SET search_path = public
AS $$
  SELECT CASE
    WHEN p_provider = 'email' THEN
      CASE WHEN nullif(btrim(p_identity ->> 'email'), '') IS NULL THEN NULL
        ELSE encode(sha256(convert_to('email:' || lower(btrim(p_identity ->> 'email')), 'UTF8')), 'hex') END
    WHEN nullif(btrim(p_provider_id), '') IS NULL THEN NULL
    ELSE encode(sha256(convert_to(p_provider || ':' || btrim(p_provider_id), 'UTF8')), 'hex')
  END;
$$;

REVOKE ALL ON FUNCTION public.identity_hash(TEXT, TEXT, JSONB) FROM PUBLIC, anon, authenticated;
GRANT EXECUTE ON FUNCTION public.identity_hash(TEXT, TEXT, JSONB) TO service_role;

-- Called by `delete-account` right before the auth row goes. Returns how many
-- identities were recorded. Also drops rows older than 30 days.
CREATE OR REPLACE FUNCTION public.record_deleted_identity(p_user UUID)
RETURNS INTEGER
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = public
AS $$
DECLARE
  v_day DATE := (now() AT TIME ZONE 'UTC')::date;
  v_usage JSONB;
  v_n INTEGER;
BEGIN
  IF p_user IS NULL THEN RETURN 0; END IF;
  DELETE FROM public.deleted_identity_hashes WHERE deleted_at < now() - interval '30 days';

  SELECT COALESCE(jsonb_object_agg(kind, calls), '{}'::jsonb) INTO v_usage
    FROM public.ai_usage WHERE user_id = p_user AND day = v_day;

  INSERT INTO public.deleted_identity_hashes (identity_hash, deleted_at, ai_day, ai_usage)
  SELECT DISTINCT h, now(), v_day, v_usage
    FROM (SELECT public.identity_hash(i.provider, i.provider_id, i.identity_data) AS h
            FROM auth.identities i WHERE i.user_id = p_user) s
   WHERE h IS NOT NULL
  ON CONFLICT (identity_hash) DO UPDATE
    SET deleted_at = excluded.deleted_at, ai_day = excluded.ai_day, ai_usage = excluded.ai_usage;
  GET DIAGNOSTICS v_n = ROW_COUNT;
  RETURN v_n;
END;
$$;

REVOKE ALL ON FUNCTION public.record_deleted_identity(UUID) FROM PUBLIC, anon, authenticated;
GRANT EXECUTE ON FUNCTION public.record_deleted_identity(UUID) TO service_role;

-- New identity: if it was deleted in the last 30 days, mark the account and
-- carry the deleted account's AI usage of the same UTC day. Never fails the
-- sign-up.
CREATE OR REPLACE FUNCTION public.match_reentered_identity()
RETURNS TRIGGER
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = public
AS $$
DECLARE
  v_row public.deleted_identity_hashes;
BEGIN
  BEGIN
    SELECT * INTO v_row FROM public.deleted_identity_hashes
     WHERE identity_hash = public.identity_hash(NEW.provider, NEW.provider_id, NEW.identity_data)
       AND deleted_at >= now() - interval '30 days';
    IF FOUND THEN
      INSERT INTO public.account_reentries (user_id) VALUES (NEW.user_id) ON CONFLICT (user_id) DO NOTHING;
      IF v_row.ai_day = (now() AT TIME ZONE 'UTC')::date THEN
        INSERT INTO public.ai_usage (user_id, day, kind, calls)
        SELECT NEW.user_id, v_row.ai_day, u.key, u.value::int
          FROM jsonb_each_text(v_row.ai_usage) u
         WHERE u.value ~ '^\d+$'
        ON CONFLICT (user_id, day, kind) DO UPDATE SET calls = GREATEST(public.ai_usage.calls, excluded.calls);
      END IF;
    END IF;
  EXCEPTION WHEN others THEN
    RAISE WARNING 'match_reentered_identity: %', SQLERRM;
  END;
  RETURN NEW;
END;
$$;

REVOKE ALL ON FUNCTION public.match_reentered_identity() FROM PUBLIC, anon, authenticated;

DROP TRIGGER IF EXISTS on_auth_identity_created_reentry ON auth.identities;
CREATE TRIGGER on_auth_identity_created_reentry
  AFTER INSERT ON auth.identities
  FOR EACH ROW EXECUTE FUNCTION public.match_reentered_identity();

-- ── claim_quest_reward: cả hai thay đổi ──
CREATE OR REPLACE FUNCTION public.claim_quest_reward(
  p_ref_key TEXT,
  p_reason TEXT DEFAULT ''
)
RETURNS INTEGER
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = public
AS $$
DECLARE
  v_uid UUID := auth.uid();
  v_amount INTEGER;
  v_today INTEGER;
  v_rows INTEGER;
  v_day DATE;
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

  -- tài khoản tạo lại trong 30 ngày sau khi xoá: không có quà chào mừng lần hai (02/01/2027)
  IF p_ref_key = 'welcome' AND EXISTS (SELECT 1 FROM public.account_reentries WHERE user_id = v_uid) THEN
    RETURN 0;
  END IF;

  -- khoá khám phá (`x:`) một lần trọn đời: ngoài trần ngày, và không tính vào trần
  IF p_ref_key NOT LIKE 'x:%' THEN
    v_day := public.reward_day(p_ref_key, now());
    SELECT COALESCE(SUM(amount), 0) INTO v_today
      FROM public.mascot_transactions
     WHERE user_id = v_uid
       AND amount > 0
       AND COALESCE(ref_key, '') NOT LIKE 'x:%'
       -- khoá ngày hợp lệ trong [hôm nay − 2, hôm nay + 1]: bốn ngày gần nhất đủ
       AND created_at >= now() - interval '4 days'
       AND public.reward_day(COALESCE(ref_key, ''), created_at) = v_day;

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

REVOKE ALL ON FUNCTION public.claim_quest_reward(TEXT, TEXT) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.claim_quest_reward(TEXT, TEXT) TO authenticated, service_role;
