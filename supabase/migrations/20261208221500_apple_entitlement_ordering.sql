-- Idempotency and event ordering for Apple entitlements (Phase B4).
--
-- B3 made ownership claiming and entitlement persistence atomic, but the RPC
-- still applied whichever Apple observation arrived last at the database.
-- Two handlers can fetch Apple state at different times and then race to
-- write: a stale "active" observation fetched before a revocation could land
-- after the revocation write and resurrect access. Notification arrival
-- order is not chronology, so the ledger now stores a per-chain watermark:
-- the Apple-signed observation time (signedDate of the current transaction /
-- renewal info, fetched over TLS from Apple) plus the last applied state.
--
--   event_at <  watermark  -> 'stale_event', no entitlement write
--   same state again       -> 'duplicate', watermark advances, no
--                             entitlement write (updated_at untouched)
--   otherwise              -> 'applied', entitlement + watermark atomically
--
-- No notification-UUID dedupe table: the webhook payload is unverified by
-- design (only a hint to re-ask Apple), so keying durable dedupe on its UUID
-- would let a forged POST pre-mark a real notification as processed. The
-- apply itself is idempotent, which makes duplicate delivery harmless
-- without trusting payload identity.
--
-- Deploy note: this migration drops the B3 RPC signature. Apply it together
-- with the B4 verify-purchase/store-webhook functions; B3 handlers calling
-- the old signature will fail closed (500/503, retryable) until updated.
-- Rows claimed under B3 have a NULL watermark; their first B4 apply
-- establishes it, so ordering protection starts from that apply.
--
-- B4: watermark chronology theo signedDate Apple trên từng chain; event cũ
-- hơn bị bỏ qua, duplicate không ghi lại entitlement. Không dedupe theo
-- notification UUID vì payload webhook chưa verify. Áp migration cùng lúc
-- với hai Edge Function B4; handler B3 cũ sẽ fail closed tới khi cập nhật.

ALTER TABLE public.apple_transaction_ownership
  ADD COLUMN IF NOT EXISTS last_transaction_id TEXT,
  ADD COLUMN IF NOT EXISTS last_event_at TIMESTAMPTZ,
  ADD COLUMN IF NOT EXISTS last_applied_tier TEXT
    CHECK (last_applied_tier IN ('free', 'plus', 'max')),
  ADD COLUMN IF NOT EXISTS last_applied_expires_at TIMESTAMPTZ;

DROP FUNCTION IF EXISTS public.apply_apple_entitlement(
  UUID, TEXT, TEXT, TEXT, TEXT, TIMESTAMPTZ, BOOLEAN
);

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
  existing_store TEXT;
  existing_expires_at TIMESTAMPTZ;
  incoming_expires_at TIMESTAMPTZ :=
    CASE WHEN p_tier = 'free' THEN NULL ELSE p_expires_at END;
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
  IF ledger.last_event_at IS NOT NULL AND p_event_at = ledger.last_event_at THEN
    IF ledger.last_applied_tier = p_tier
       AND ledger.last_applied_expires_at IS NOT DISTINCT FROM incoming_expires_at THEN
      RETURN 'duplicate';
    END IF;
    IF p_tier <> 'free' AND ledger.last_applied_tier = 'free' THEN
      RETURN 'stale_event';
    END IF;
    IF p_tier <> 'free' AND ledger.last_applied_tier <> 'free'
       AND COALESCE(incoming_expires_at, 'infinity'::timestamptz)
           <= COALESCE(ledger.last_applied_expires_at, 'infinity'::timestamptz) THEN
      RETURN 'stale_event';
    END IF;
  END IF;

  IF ledger.last_event_at IS NOT NULL
     AND ledger.last_applied_tier = p_tier
     AND ledger.last_applied_expires_at IS NOT DISTINCT FROM incoming_expires_at THEN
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
      CASE WHEN p_environment = 'sandbox' THEN 'apple-sandbox' ELSE 'apple' END,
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
    outcome := 'applied';
  END IF;

  UPDATE public.apple_transaction_ownership SET
    last_transaction_id = btrim(p_transaction_id),
    last_event_at = p_event_at,
    last_applied_tier = p_tier,
    last_applied_expires_at = incoming_expires_at
  WHERE bundle_id = btrim(p_bundle_id)
    AND environment = p_environment
    AND original_transaction_id = btrim(p_original_transaction_id);

  RETURN outcome;
END;
$$;

REVOKE EXECUTE ON FUNCTION public.apply_apple_entitlement(
  UUID, TEXT, TEXT, TEXT, TEXT, TIMESTAMPTZ, BOOLEAN, TEXT, TIMESTAMPTZ
) FROM PUBLIC, anon, authenticated;
GRANT EXECUTE ON FUNCTION public.apply_apple_entitlement(
  UUID, TEXT, TEXT, TEXT, TEXT, TIMESTAMPTZ, BOOLEAN, TEXT, TIMESTAMPTZ
) TO service_role;
