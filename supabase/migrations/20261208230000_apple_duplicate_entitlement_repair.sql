-- Repair the persisted entitlement on duplicate Apple observations (B4-01).
--
-- B4 duplicate detection compared the incoming verified state only with the
-- per-chain ledger watermark. Entitlements are one row per user, so another
-- chain can overwrite that row after this chain was applied; a later restore
-- of this chain then returned 'duplicate' without repairing the row, while
-- verify-purchase reported the verified tier and current_tier() kept reading
-- the other chain's tier. The duplicate branch now also compares the locked
-- entitlement row (tier, store, transaction, expiry) with the verified state
-- and upserts only when they differ. A truly identical duplicate still does
-- not rewrite the entitlement row or its updated_at. Ownership, ordering,
-- Sandbox isolation, and the RPC signature are unchanged.
--
-- B4-01: duplicate đối chiếu thêm entitlement row đang lưu với trạng thái
-- Apple đã verify và chỉ upsert sửa khi lệch (ví dụ chain khác đã ghi đè
-- dòng duy nhất của user); duplicate identical giữ nguyên updated_at.
-- Không đổi ownership, ordering, Sandbox isolation hay chữ ký RPC.

CREATE OR REPLACE FUNCTION public.apply_apple_entitlement(
  p_user_id UUID,
  p_bundle_id TEXT,
  p_environment TEXT,
  p_original_transaction_id TEXT,
  p_tier TEXT,
  p_expires_at TIMESTAMPTZ,
  p_allow_claim BOOLEAN,
  p_transaction_id TEXT,
  p_event_at TIMESTAMPTZ
)
RETURNS TEXT
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = public
AS $$
DECLARE
  ledger RECORD;
  existing_found BOOLEAN;
  existing_tier TEXT;
  existing_store TEXT;
  existing_store_txn_id TEXT;
  existing_expires_at TIMESTAMPTZ;
  incoming_expires_at TIMESTAMPTZ :=
    CASE WHEN p_tier = 'free' THEN NULL ELSE p_expires_at END;
  expected_store TEXT :=
    CASE WHEN p_environment = 'sandbox' THEN 'apple-sandbox' ELSE 'apple' END;
  duplicate_state BOOLEAN;
  entitlement_matches BOOLEAN;
  outcome TEXT;
BEGIN
  IF p_user_id IS NULL
     OR p_bundle_id IS NULL OR btrim(p_bundle_id) = ''
     OR p_environment NOT IN ('production', 'sandbox')
     OR p_original_transaction_id IS NULL OR btrim(p_original_transaction_id) = ''
     OR p_tier NOT IN ('free', 'plus', 'max')
     OR p_allow_claim IS NULL
     OR p_transaction_id IS NULL OR btrim(p_transaction_id) = ''
     OR p_event_at IS NULL
     -- A far-future watermark would poison the chain permanently; Apple
     -- signedDate is an observation time, so reject implausible values.
     OR p_event_at < TIMESTAMPTZ '2020-01-01 00:00:00+00'
     OR p_event_at > now() + interval '1 day' THEN
    RAISE EXCEPTION 'invalid apple entitlement arguments' USING ERRCODE = '22023';
  END IF;

  IF NOT EXISTS (SELECT 1 FROM auth.users WHERE id = p_user_id) THEN
    RAISE EXCEPTION 'apple entitlement user does not exist' USING ERRCODE = '23503';
  END IF;

  -- Serialize entitlement application per account so the Sandbox guard, the
  -- ordering watermark, and the entitlement upsert cannot race another
  -- write for the same user. Cross-account claims on one chain serialize
  -- on the ledger primary key.
  PERFORM pg_advisory_xact_lock(hashtextextended(p_user_id::text, 0));

  SELECT tier, store, store_txn_id, expires_at
    INTO existing_tier, existing_store, existing_store_txn_id, existing_expires_at
  FROM public.entitlements
  WHERE user_id = p_user_id
  FOR UPDATE;
  existing_found := FOUND;

  IF p_environment = 'sandbox'
     AND existing_store = 'apple'
     AND (existing_expires_at IS NULL OR existing_expires_at > now()) THEN
    RETURN 'sandbox_over_production_blocked';
  END IF;

  IF p_allow_claim THEN
    INSERT INTO public.apple_transaction_ownership (
      bundle_id, environment, original_transaction_id, user_id
    ) VALUES (
      btrim(p_bundle_id), p_environment, btrim(p_original_transaction_id), p_user_id
    )
    ON CONFLICT (bundle_id, environment, original_transaction_id) DO NOTHING;
  END IF;

  SELECT * INTO ledger
  FROM public.apple_transaction_ownership
  WHERE bundle_id = btrim(p_bundle_id)
    AND environment = p_environment
    AND original_transaction_id = btrim(p_original_transaction_id)
  FOR UPDATE;

  IF NOT FOUND THEN
    RETURN 'unknown_ownership';
  END IF;
  IF ledger.user_id IS DISTINCT FROM p_user_id THEN
    RETURN 'ownership_conflict';
  END IF;

  -- Ordering guard. Equal timestamps are resolved toward safety: a
  -- revocation/expiry (free) may replace paid, paid may never replace a
  -- same-instant free, and paid never shrinks its own expiry.
  IF ledger.last_event_at IS NOT NULL AND p_event_at < ledger.last_event_at THEN
    RETURN 'stale_event';
  END IF;

  duplicate_state := ledger.last_event_at IS NOT NULL
    AND ledger.last_applied_tier = p_tier
    AND ledger.last_applied_expires_at IS NOT DISTINCT FROM incoming_expires_at;

  IF ledger.last_event_at IS NOT NULL
     AND p_event_at = ledger.last_event_at
     AND NOT duplicate_state THEN
    IF p_tier <> 'free' AND ledger.last_applied_tier = 'free' THEN
      RETURN 'stale_event';
    END IF;
    IF p_tier <> 'free' AND ledger.last_applied_tier <> 'free'
       AND COALESCE(incoming_expires_at, 'infinity'::timestamptz)
           <= COALESCE(ledger.last_applied_expires_at, 'infinity'::timestamptz) THEN
      RETURN 'stale_event';
    END IF;
  END IF;

  -- B4-01: a duplicate against this chain's ledger is only a true no-op when
  -- the single per-user entitlement row still carries this verified state.
  -- Another chain may have overwritten that row in between; then the
  -- duplicate restore must repair it in this same transaction instead of
  -- concealing the inconsistency behind a 'duplicate' outcome.
  entitlement_matches := existing_found
    AND existing_tier = p_tier
    AND existing_store = expected_store
    AND existing_store_txn_id = btrim(p_original_transaction_id)
    AND existing_expires_at IS NOT DISTINCT FROM incoming_expires_at;

  IF duplicate_state AND entitlement_matches THEN
    -- Idempotent retry / duplicate delivery: advance only the watermark so
    -- an intermediate stale observation cannot slip in afterwards. The
    -- entitlement row (including updated_at) is not rewritten.
    outcome := 'duplicate';
  ELSE
    INSERT INTO public.entitlements (
      user_id, tier, store, store_txn_id, expires_at, updated_at
    ) VALUES (
      p_user_id,
      p_tier,
      expected_store,
      btrim(p_original_transaction_id),
      incoming_expires_at,
      now()
    )
    ON CONFLICT (user_id) DO UPDATE SET
      tier = EXCLUDED.tier,
      store = EXCLUDED.store,
      store_txn_id = EXCLUDED.store_txn_id,
      expires_at = EXCLUDED.expires_at,
      updated_at = EXCLUDED.updated_at;
    outcome := CASE WHEN duplicate_state THEN 'duplicate' ELSE 'applied' END;
  END IF;

  -- An equal-timestamp duplicate needs no watermark rewrite; a newer
  -- duplicate advances it, and an applied state always records its state.
  IF outcome = 'applied'
     OR ledger.last_event_at IS NULL
     OR p_event_at > ledger.last_event_at THEN
    UPDATE public.apple_transaction_ownership SET
      last_transaction_id = btrim(p_transaction_id),
      last_event_at = p_event_at,
      last_applied_tier = p_tier,
      last_applied_expires_at = incoming_expires_at
    WHERE bundle_id = btrim(p_bundle_id)
      AND environment = p_environment
      AND original_transaction_id = btrim(p_original_transaction_id);
  END IF;

  RETURN outcome;
END;
$$;

REVOKE EXECUTE ON FUNCTION public.apply_apple_entitlement(
  UUID, TEXT, TEXT, TEXT, TEXT, TIMESTAMPTZ, BOOLEAN, TEXT, TIMESTAMPTZ
) FROM PUBLIC, anon, authenticated;
GRANT EXECUTE ON FUNCTION public.apply_apple_entitlement(
  UUID, TEXT, TEXT, TEXT, TEXT, TIMESTAMPTZ, BOOLEAN, TEXT, TIMESTAMPTZ
) TO service_role;
