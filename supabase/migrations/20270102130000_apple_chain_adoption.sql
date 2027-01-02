-- Restoring an App Store subscription after deleting the account and signing
-- up again with the same Apple ID (Kiệt 02/01/2027, "chuyển khi khôi phục").
--
-- Before: deleting an account set `apple_transaction_ownership.user_id` to
-- NULL and kept the chain locked for good (B3), and every renewal still
-- carries the deleted account's `appAccountToken`. A person who deleted their
-- account but kept paying Apple could never use the subscription again.
--
-- After:
--   * `record_deleted_identity` (20270102120000) also stamps each ownership
--     row of the account being deleted with the one-way hashes of its
--     **Apple** sign-in identities (`deleted_owner_hashes`). Email identities
--     do not count: an email sign-up can name an address nobody has proven,
--     and the subscription belongs to an Apple ID anyway.
--   * `adopt_deleted_apple_chain`, called by `verify-purchase` only when the
--     transaction's token is not the caller, moves a chain to the caller when
--     (a) the token's account no longer exists, (b) the chain has no owner,
--     and (c) one of the caller's Apple identity hashes is in the stamp. A
--     chain owned by a living account is never moved, exactly as before.
--   * `apple_chain_owner` lets `store-webhook` write renewals that still carry
--     a deleted account's token to the account that adopted the chain.
--
-- Tiếng Việt: người xoá tài khoản rồi đăng ký lại bằng CÙNG Apple ID khôi phục
-- được gói App Store còn hạn. Gói của một tài khoản còn hoạt động vẫn không
-- chuyển được. Chỉ giữ dấu băm một chiều trên dòng sổ giao dịch.

ALTER TABLE public.apple_transaction_ownership
  ADD COLUMN IF NOT EXISTS deleted_owner_hashes TEXT[];

-- The Apple identity hashes of one account.
CREATE OR REPLACE FUNCTION public.apple_identity_hashes(p_user UUID)
RETURNS TEXT[]
LANGUAGE sql
STABLE
SECURITY DEFINER
SET search_path = public
AS $$
  SELECT COALESCE(array_agg(DISTINCT h) FILTER (WHERE h IS NOT NULL), '{}')
    FROM (SELECT public.identity_hash(i.provider, i.provider_id, i.identity_data) AS h
            FROM auth.identities i
           WHERE i.user_id = p_user AND i.provider = 'apple') s;
$$;

REVOKE ALL ON FUNCTION public.apple_identity_hashes(UUID) FROM PUBLIC, anon, authenticated;
GRANT EXECUTE ON FUNCTION public.apple_identity_hashes(UUID) TO service_role;

-- Same body as 20270102120000, plus the ownership stamp.
CREATE OR REPLACE FUNCTION public.record_deleted_identity(p_user UUID)
RETURNS INTEGER
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = public
AS $$
DECLARE
  v_day DATE := (now() AT TIME ZONE 'UTC')::date;
  v_usage JSONB;
  v_apple TEXT[];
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

  -- giữ dấu băm Apple trên sổ giao dịch để khôi phục gói khi đăng ký lại
  v_apple := public.apple_identity_hashes(p_user);
  IF cardinality(v_apple) > 0 THEN
    UPDATE public.apple_transaction_ownership
       SET deleted_owner_hashes = v_apple
     WHERE user_id = p_user;
  END IF;
  RETURN v_n;
END;
$$;

REVOKE ALL ON FUNCTION public.record_deleted_identity(UUID) FROM PUBLIC, anon, authenticated;
GRANT EXECUTE ON FUNCTION public.record_deleted_identity(UUID) TO service_role;

-- Returns 'owned' (chain already the caller's), 'adopted' (moved to the
-- caller now) or 'refused'. Never moves a chain whose owner exists.
CREATE OR REPLACE FUNCTION public.adopt_deleted_apple_chain(
  p_user_id UUID,
  p_token UUID,
  p_bundle_id TEXT,
  p_environment TEXT,
  p_original_transaction_id TEXT
)
RETURNS TEXT
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = public
AS $$
DECLARE
  ledger RECORD;
BEGIN
  IF p_user_id IS NULL OR p_token IS NULL
     OR p_bundle_id IS NULL OR btrim(p_bundle_id) = ''
     OR p_environment NOT IN ('production', 'sandbox')
     OR p_original_transaction_id IS NULL OR btrim(p_original_transaction_id) = '' THEN
    RETURN 'refused';
  END IF;

  PERFORM pg_advisory_xact_lock(hashtextextended(p_user_id::text, 0));

  SELECT * INTO ledger
    FROM public.apple_transaction_ownership
   WHERE bundle_id = btrim(p_bundle_id)
     AND environment = p_environment
     AND original_transaction_id = btrim(p_original_transaction_id)
   FOR UPDATE;
  IF NOT FOUND THEN RETURN 'refused'; END IF;

  -- mã trên giao dịch phải là của một tài khoản đã xoá
  IF EXISTS (SELECT 1 FROM auth.users WHERE id = p_token) THEN
    RETURN 'refused';
  END IF;

  IF ledger.user_id = p_user_id THEN RETURN 'owned'; END IF;
  IF ledger.user_id IS NOT NULL THEN RETURN 'refused'; END IF;

  IF ledger.deleted_owner_hashes IS NULL
     OR NOT (ledger.deleted_owner_hashes && public.apple_identity_hashes(p_user_id)) THEN
    RETURN 'refused';
  END IF;

  UPDATE public.apple_transaction_ownership
     SET user_id = p_user_id, claimed_at = now(), deleted_owner_hashes = NULL
   WHERE bundle_id = ledger.bundle_id
     AND environment = ledger.environment
     AND original_transaction_id = ledger.original_transaction_id;
  RETURN 'adopted';
END;
$$;

REVOKE ALL ON FUNCTION public.adopt_deleted_apple_chain(UUID, UUID, TEXT, TEXT, TEXT) FROM PUBLIC, anon, authenticated;
GRANT EXECUTE ON FUNCTION public.adopt_deleted_apple_chain(UUID, UUID, TEXT, TEXT, TEXT) TO service_role;

-- The account a chain belongs to now, or NULL.
CREATE OR REPLACE FUNCTION public.apple_chain_owner(
  p_bundle_id TEXT,
  p_environment TEXT,
  p_original_transaction_id TEXT
)
RETURNS UUID
LANGUAGE sql
STABLE
SECURITY DEFINER
SET search_path = public
AS $$
  SELECT user_id FROM public.apple_transaction_ownership
   WHERE bundle_id = btrim(p_bundle_id)
     AND environment = p_environment
     AND original_transaction_id = btrim(p_original_transaction_id);
$$;

REVOKE ALL ON FUNCTION public.apple_chain_owner(TEXT, TEXT, TEXT) FROM PUBLIC, anon, authenticated;
GRANT EXECUTE ON FUNCTION public.apple_chain_owner(TEXT, TEXT, TEXT) TO service_role;
