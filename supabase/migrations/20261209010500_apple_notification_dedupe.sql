-- Verified Apple notification deduplication ledger (B4-02).
--
-- B4 deliberately avoided deduplicating on the webhook notificationUUID
-- because the payload was unverified: a forged POST could pre-mark a
-- legitimate notification. B4-02 verifies the outer ASSN V2 JWS (and its
-- nested signed data) with Apple's official library before the UUID is
-- read, so the authenticated UUID can now key a durable ledger scoped by
-- (bundle_id, environment). The payload hash detects the same UUID
-- arriving with different signed content. Ledger insertion and the
-- entitlement apply commit in one RPC transaction, so a transient
-- failure leaves no processed mark and Apple retry remains safe; a
-- same-hash duplicate still runs the idempotent apply, preserving B4-01
-- duplicate repair. The old 9-argument RPC is dropped; the new signature
-- defaults the notification parameters to NULL so verify-purchase calls
-- are unchanged. Deploy with the B4-02 Edge Functions together.
--
-- B4-02: sổ dedupe chỉ dùng notificationUUID sau khi verify JWS; hash
-- phát hiện cùng UUID khác nội dung; ghi sổ và apply cùng một transaction
-- nên lỗi tạm thời không để lại dấu đã xử lý, retry vẫn an toàn.

CREATE TABLE IF NOT EXISTS public.apple_notification_events (
  bundle_id TEXT NOT NULL,
  environment TEXT NOT NULL CHECK (environment IN ('production', 'sandbox')),
  notification_uuid UUID NOT NULL,
  payload_hash TEXT NOT NULL CHECK (payload_hash ~ '^[0-9a-f]{64}$'),
  first_seen_at TIMESTAMPTZ NOT NULL DEFAULT now(),
  PRIMARY KEY (bundle_id, environment, notification_uuid)
);

ALTER TABLE public.apple_notification_events ENABLE ROW LEVEL SECURITY;
REVOKE ALL ON TABLE public.apple_notification_events FROM PUBLIC, anon, authenticated;
GRANT ALL ON TABLE public.apple_notification_events TO service_role;

DROP FUNCTION IF EXISTS public.apply_apple_entitlement(
  UUID, TEXT, TEXT, TEXT, TEXT, TIMESTAMPTZ, BOOLEAN, TEXT, TIMESTAMPTZ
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
  p_event_at TIMESTAMPTZ,
  p_notification_uuid UUID DEFAULT NULL,
  p_notification_hash TEXT DEFAULT NULL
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

  -- B4-02 verified-notification deduplication. The UUID reaches this RPC
  -- only after outer JWS verification in the webhook, so a forged request
  -- cannot reserve a legitimate notification's identity. The ledger row
  -- commits atomically with the entitlement apply below: a transient
  -- failure rolls both back and Apple retry stays safe. A duplicate with
  -- the same payload hash still runs the idempotent apply (so B4-01
  -- repair is never bypassed); the same UUID with different signed
  -- content is a conflict and mutates nothing.
  IF p_notification_uuid IS NOT NULL THEN
    IF p_notification_hash IS NULL OR p_notification_hash !~ '^[0-9a-f]{64}$' THEN
      RAISE EXCEPTION 'invalid apple notification hash' USING ERRCODE = '22023';
    END IF;
    INSERT INTO public.apple_notification_events (
      bundle_id, environment, notification_uuid, payload_hash
    ) VALUES (
      btrim(p_bundle_id), p_environment, p_notification_uuid, p_notification_hash
    )
    ON CONFLICT (bundle_id, environment, notification_uuid) DO NOTHING;
    IF NOT EXISTS (
      SELECT 1 FROM public.apple_notification_events
      WHERE bundle_id = btrim(p_bundle_id)
        AND environment = p_environment
        AND notification_uuid = p_notification_uuid
        AND payload_hash = p_notification_hash
    ) THEN
      RETURN 'notification_conflict';
    END IF;
  ELSIF p_notification_hash IS NOT NULL THEN
    RAISE EXCEPTION 'notification hash without uuid' USING ERRCODE = '22023';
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
  UUID, TEXT, TEXT, TEXT, TEXT, TIMESTAMPTZ, BOOLEAN, TEXT, TIMESTAMPTZ, UUID, TEXT
) FROM PUBLIC, anon, authenticated;
GRANT EXECUTE ON FUNCTION public.apply_apple_entitlement(
  UUID, TEXT, TEXT, TEXT, TEXT, TIMESTAMPTZ, BOOLEAN, TEXT, TIMESTAMPTZ, UUID, TEXT
) TO service_role;
