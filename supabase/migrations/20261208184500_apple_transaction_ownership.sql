-- Strict Apple transaction ownership (Phase B3).
--
-- A permanent ledger, separate from current entitlement state, binds one
-- Apple original-transaction chain to exactly one ASCND account. Deleting the
-- account sets user_id to NULL but deliberately does not release the chain.
--
-- Historical entitlement rows do not store bundle_id, and this migration
-- cannot read the Edge Function APPLE_BUNDLE_ID secret. It therefore refuses
-- to guess a bundle or silently backfill any historical transaction row.
-- Resolve that product/operations decision before applying this migration to
-- a database that already contains Apple entitlement rows.
--
-- Sổ ownership vĩnh viễn tách khỏi entitlement hiện tại. Xoá tài khoản chỉ
-- đặt user_id thành NULL, không giải phóng chain. Dòng lịch sử không lưu
-- bundle_id nên migration không đoán và không tự backfill dòng mơ hồ.

CREATE OR REPLACE FUNCTION public.apple_ownership_backfill_preflight()
RETURNS void
LANGUAGE plpgsql
SET search_path = public
AS $$
DECLARE
  duplicate_count bigint;
  blank_count bigint;
  unknown_store_count bigint;
  historical_count bigint;
  paid_without_transaction_count bigint;
BEGIN
  SELECT count(*) INTO duplicate_count
  FROM (
    SELECT store, store_txn_id
    FROM public.entitlements
    WHERE store_txn_id IS NOT NULL AND btrim(store_txn_id) <> ''
    GROUP BY store, store_txn_id
    HAVING count(*) > 1
  ) duplicates;

  SELECT count(*) INTO blank_count
  FROM public.entitlements
  WHERE store_txn_id IS NOT NULL AND btrim(store_txn_id) = '';

  SELECT count(*) INTO unknown_store_count
  FROM public.entitlements
  WHERE store_txn_id IS NOT NULL
    AND btrim(store_txn_id) <> ''
    AND store IS DISTINCT FROM 'apple'
    AND store IS DISTINCT FROM 'apple-sandbox';

  SELECT count(*) INTO historical_count
  FROM public.entitlements
  WHERE store_txn_id IS NOT NULL AND btrim(store_txn_id) <> '';

  SELECT count(*) INTO paid_without_transaction_count
  FROM public.entitlements
  WHERE tier IN ('plus', 'max')
    AND (store_txn_id IS NULL OR btrim(store_txn_id) = '');

  IF duplicate_count > 0 OR blank_count > 0 OR unknown_store_count > 0
     OR paid_without_transaction_count > 0 THEN
    RAISE EXCEPTION
      'apple ownership backfill preflight failed: duplicates=%, blank=%, unknown_store=%, paid_without_transaction=%',
      duplicate_count, blank_count, unknown_store_count, paid_without_transaction_count;
  END IF;

  IF historical_count > 0 THEN
    RAISE EXCEPTION
      'apple ownership backfill bundle decision required: historical_rows=%',
      historical_count;
  END IF;
END;
$$;

REVOKE EXECUTE ON FUNCTION public.apple_ownership_backfill_preflight()
  FROM PUBLIC, anon, authenticated;
GRANT EXECUTE ON FUNCTION public.apple_ownership_backfill_preflight()
  TO service_role;

SELECT public.apple_ownership_backfill_preflight();

CREATE TABLE IF NOT EXISTS public.apple_transaction_ownership (
  bundle_id TEXT NOT NULL CHECK (btrim(bundle_id) <> ''),
  environment TEXT NOT NULL CHECK (environment IN ('production', 'sandbox')),
  original_transaction_id TEXT NOT NULL CHECK (btrim(original_transaction_id) <> ''),
  user_id UUID REFERENCES auth.users(id) ON DELETE SET NULL,
  claimed_at TIMESTAMPTZ NOT NULL DEFAULT now(),
  PRIMARY KEY (bundle_id, environment, original_transaction_id)
);

CREATE INDEX apple_transaction_ownership_user_id_idx
  ON public.apple_transaction_ownership (user_id);

ALTER TABLE public.apple_transaction_ownership ENABLE ROW LEVEL SECURITY;
-- Deliberately no client policies: ownership is backend-only state.
REVOKE ALL ON TABLE public.apple_transaction_ownership
  FROM PUBLIC, anon, authenticated;
GRANT SELECT, INSERT, UPDATE, DELETE ON TABLE public.apple_transaction_ownership
  TO service_role;

-- Atomically claim (when explicitly allowed by verify-purchase) and apply an
-- entitlement. Webhooks pass p_allow_claim=false and can only update a chain
-- whose ownership was already established by authenticated verification.
CREATE OR REPLACE FUNCTION public.apply_apple_entitlement(
  p_user_id UUID,
  p_bundle_id TEXT,
  p_environment TEXT,
  p_original_transaction_id TEXT,
  p_tier TEXT,
  p_expires_at TIMESTAMPTZ,
  p_allow_claim BOOLEAN
)
RETURNS TEXT
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = public
AS $$
DECLARE
  existing_owner UUID;
  inserted_owner UUID;
  existing_store TEXT;
  existing_expires_at TIMESTAMPTZ;
BEGIN
  IF p_user_id IS NULL
     OR p_bundle_id IS NULL OR btrim(p_bundle_id) = ''
     OR p_environment NOT IN ('production', 'sandbox')
     OR p_original_transaction_id IS NULL OR btrim(p_original_transaction_id) = ''
     OR p_tier NOT IN ('free', 'plus', 'max')
     OR p_allow_claim IS NULL THEN
    RAISE EXCEPTION 'invalid apple entitlement arguments' USING ERRCODE = '22023';
  END IF;

  IF NOT EXISTS (SELECT 1 FROM auth.users WHERE id = p_user_id) THEN
    RAISE EXCEPTION 'apple entitlement user does not exist' USING ERRCODE = '23503';
  END IF;

  -- Serialize entitlement application per account so the Sandbox guard and
  -- the entitlement upsert cannot race a Production write for the same user.
  PERFORM pg_advisory_xact_lock(hashtextextended(p_user_id::text, 0));

  SELECT store, expires_at
    INTO existing_store, existing_expires_at
  FROM public.entitlements
  WHERE user_id = p_user_id
  FOR UPDATE;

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
    ON CONFLICT (bundle_id, environment, original_transaction_id) DO NOTHING
    RETURNING user_id INTO inserted_owner;
  END IF;

  IF inserted_owner IS NULL THEN
    SELECT user_id INTO existing_owner
    FROM public.apple_transaction_ownership
    WHERE bundle_id = btrim(p_bundle_id)
      AND environment = p_environment
      AND original_transaction_id = btrim(p_original_transaction_id);

    IF NOT FOUND THEN
      RETURN 'unknown_ownership';
    END IF;
    IF existing_owner IS DISTINCT FROM p_user_id THEN
      RETURN 'ownership_conflict';
    END IF;
  END IF;

  INSERT INTO public.entitlements (
    user_id, tier, store, store_txn_id, expires_at, updated_at
  ) VALUES (
    p_user_id,
    p_tier,
    CASE WHEN p_environment = 'sandbox' THEN 'apple-sandbox' ELSE 'apple' END,
    btrim(p_original_transaction_id),
    CASE WHEN p_tier = 'free' THEN NULL ELSE p_expires_at END,
    now()
  )
  ON CONFLICT (user_id) DO UPDATE SET
    tier = EXCLUDED.tier,
    store = EXCLUDED.store,
    store_txn_id = EXCLUDED.store_txn_id,
    expires_at = EXCLUDED.expires_at,
    updated_at = EXCLUDED.updated_at;

  RETURN 'applied';
END;
$$;

REVOKE EXECUTE ON FUNCTION public.apply_apple_entitlement(
  UUID, TEXT, TEXT, TEXT, TEXT, TIMESTAMPTZ, BOOLEAN
) FROM PUBLIC, anon, authenticated;
GRANT EXECUTE ON FUNCTION public.apply_apple_entitlement(
  UUID, TEXT, TEXT, TEXT, TEXT, TIMESTAMPTZ, BOOLEAN
) TO service_role;

-- Production access is granted only by a Production Apple entitlement. A
-- Sandbox row may exist in an isolated test database, but it never satisfies
-- the production tier function.
CREATE OR REPLACE FUNCTION public.current_tier()
RETURNS TEXT
LANGUAGE sql
STABLE
SECURITY DEFINER
SET search_path = public
AS $$
  SELECT COALESCE(
    (SELECT tier FROM public.entitlements
      WHERE user_id = auth.uid()
        AND store = 'apple'
        AND (expires_at IS NULL OR expires_at > now())),
    'free');
$$;

REVOKE EXECUTE ON FUNCTION public.current_tier() FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.current_tier() TO authenticated;
