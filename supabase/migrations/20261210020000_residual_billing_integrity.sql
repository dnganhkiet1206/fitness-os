-- Residual billing integrity: historical candidate retirement on a
-- verified Production free observation that cannot be applied.
--
-- D.2-B preserves a historical paid candidate (historical_* columns) until
-- its own chain is observed. But when that observation arrived through the
-- webhook (no claim) and the chain had no ledger row
-- (unknown_ownership) or was locked to another/deleted account
-- (ownership_conflict), apply_apple_entitlement returned before the
-- retirement code, so an expired/revoked historical chain kept granting
-- its preserved tier (forever, for a lifetime candidate). A verified
-- Production free observation of exactly that chain now retires the
-- candidate and re-resolves the projection from the remaining eligible
-- chains, without creating, claiming, or transferring ownership and
-- without touching the other owner's ledger row. A paid observation does
-- not retire it (the paid state cannot be applied to this user without
-- ownership, so preservation stands), and a Sandbox observation never
-- retires a Production candidate. The outcome strings are unchanged, so
-- handler acknowledgement behaviour is unchanged.
--
-- Quan sát Production free đã verify của chính chain lịch sử nay thu hồi
-- candidate lịch sử kể cả khi ownership chưa thiết lập hoặc bị khoá ở tài
-- khoản khác, không tạo/chuyển ownership; quan sát paid hoặc Sandbox
-- không thu hồi.

-- Retire the historical candidate for one chain and re-resolve the
-- projection. Caller must already have verified a Production free
-- observation of this exact chain for this user (apply_apple_entitlement
-- is the only caller); service-role only like the resolver.
CREATE OR REPLACE FUNCTION public.retire_historical_apple_candidate(
  p_user_id UUID,
  p_original_transaction_id TEXT
)
RETURNS VOID
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = public
AS $$
DECLARE
  existing RECORD;
  resolved RECORD;
BEGIN
  SELECT tier, store, store_txn_id, expires_at,
         historical_tier, historical_store_txn_id, historical_expires_at
    INTO existing
  FROM public.entitlements
  WHERE user_id = p_user_id
  FOR UPDATE;
  IF NOT FOUND THEN
    RETURN;
  END IF;
  -- Candidate in its dedicated columns, or (not yet captured) as the paid
  -- Apple projection itself. Anything else is not this chain's candidate.
  IF NOT (
    existing.historical_store_txn_id = p_original_transaction_id
    OR (existing.historical_tier IS NULL
        AND existing.store = 'apple'
        AND existing.tier IN ('plus', 'max')
        AND existing.store_txn_id = p_original_transaction_id)
  ) THEN
    RETURN;
  END IF;

  -- Clear the candidate and neutralise a projection that is the candidate
  -- itself, so the resolver cannot fall back to either form of it; a
  -- projection belonging to another chain is left for the resolver.
  UPDATE public.entitlements SET
    historical_tier = NULL,
    historical_store_txn_id = NULL,
    historical_expires_at = NULL,
    tier = CASE WHEN store = 'apple' AND tier IN ('plus', 'max')
                     AND store_txn_id = p_original_transaction_id
                THEN 'free' ELSE tier END,
    expires_at = CASE WHEN store = 'apple' AND tier IN ('plus', 'max')
                           AND store_txn_id = p_original_transaction_id
                      THEN NULL ELSE expires_at END
  WHERE user_id = p_user_id;

  SELECT * INTO resolved FROM public.resolve_apple_entitlement(p_user_id);
  IF resolved.tier = 'free' AND resolved.store_txn_id IS NULL THEN
    resolved.store_txn_id := p_original_transaction_id;
  END IF;

  UPDATE public.entitlements SET
    tier = resolved.tier,
    store = resolved.store,
    store_txn_id = resolved.store_txn_id,
    expires_at = resolved.expires_at,
    updated_at = now()
  WHERE user_id = p_user_id;
END;
$$;

REVOKE EXECUTE ON FUNCTION public.retire_historical_apple_candidate(UUID, TEXT)
  FROM PUBLIC, anon, authenticated;
GRANT EXECUTE ON FUNCTION public.retire_historical_apple_candidate(UUID, TEXT)
  TO service_role;

-- Same signature/grants as D.2-B; only the unknown/conflict branches gain
-- the retirement above. Sandbox still returns before any of this when a
-- Production entitlement resolves, and the production+free condition
-- excludes Sandbox observations in every other case.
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
  existing_historical_tier TEXT;
  existing_historical_txn_id TEXT;
  existing_historical_expires_at TIMESTAMPTZ;
  hist_tier TEXT;
  hist_txn_id TEXT;
  hist_expires_at TIMESTAMPTZ;
  incoming_expires_at TIMESTAMPTZ :=
    CASE WHEN p_tier = 'free' THEN NULL ELSE p_expires_at END;
  duplicate_state BOOLEAN;
  resolved RECORD;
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
     OR p_event_at < TIMESTAMPTZ '2020-01-01 00:00:00+00'
     OR p_event_at > now() + interval '1 day' THEN
    RAISE EXCEPTION 'invalid apple entitlement arguments' USING ERRCODE = '22023';
  END IF;

  IF NOT EXISTS (SELECT 1 FROM auth.users WHERE id = p_user_id) THEN
    RAISE EXCEPTION 'apple entitlement user does not exist' USING ERRCODE = '23503';
  END IF;

  -- B4-02 verified-notification deduplication (unchanged): the UUID reaches
  -- this RPC only after outer JWS verification; ledger + apply commit
  -- atomically; same UUID with different signed content conflicts.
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

  -- Serialize per account: cross-chain updates for one user cannot race the
  -- resolver; cross-account claims on one chain serialize on the ledger PK.
  PERFORM pg_advisory_xact_lock(hashtextextended(p_user_id::text, 0));

  SELECT tier, store, store_txn_id, expires_at,
         historical_tier, historical_store_txn_id, historical_expires_at
    INTO existing_tier, existing_store, existing_store_txn_id, existing_expires_at,
         existing_historical_tier, existing_historical_txn_id,
         existing_historical_expires_at
  FROM public.entitlements
  WHERE user_id = p_user_id
  FOR UPDATE;
  existing_found := FOUND;

  -- Sandbox never overwrites an eligible (or preserved historical)
  -- Production entitlement.
  IF p_environment = 'sandbox'
     AND (SELECT tier FROM public.resolve_apple_entitlement(p_user_id))
         IN ('plus', 'max') THEN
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
    -- Residual: a verified Production *free* observation of the historical
    -- candidate's own chain retires that candidate even though ownership
    -- was never established (webhook, no claim). No ledger row is created.
    -- A paid observation does not retire it: the paid state cannot be
    -- applied to this user without ownership, so preservation stands.
    IF p_environment = 'production' AND p_tier = 'free' THEN
      PERFORM public.retire_historical_apple_candidate(
        p_user_id, btrim(p_original_transaction_id));
    END IF;
    RETURN 'unknown_ownership';
  END IF;
  IF ledger.user_id IS DISTINCT FROM p_user_id THEN
    -- Same retirement when the chain is locked to another (or a deleted)
    -- account: ownership is neither transferred nor claimed, the other
    -- owner's ledger row is untouched, and a stale free observation older
    -- than that chain's watermark does not retire anything.
    IF p_environment = 'production' AND p_tier = 'free'
       AND (ledger.last_event_at IS NULL OR p_event_at >= ledger.last_event_at) THEN
      PERFORM public.retire_historical_apple_candidate(
        p_user_id, btrim(p_original_transaction_id));
    END IF;
    RETURN 'ownership_conflict';
  END IF;

  -- B4 per-chain ordering guard (unchanged).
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

  outcome := CASE WHEN duplicate_state THEN 'duplicate' ELSE 'applied' END;

  -- Persist this chain's verified state first (newer duplicate advances the
  -- watermark), then resolve the user projection from every chain.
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

  -- Preserve the historical candidate independently of the projection
  -- before resolution may overwrite it; observing its own chain (any
  -- outcome) retires it in favour of verified per-chain state.
  hist_tier := existing_historical_tier;
  hist_txn_id := existing_historical_txn_id;
  hist_expires_at := existing_historical_expires_at;
  IF p_environment = 'production'
     AND hist_txn_id = btrim(p_original_transaction_id) THEN
    hist_tier := NULL;
    hist_txn_id := NULL;
    hist_expires_at := NULL;
  ELSIF hist_tier IS NULL AND existing_found
     AND existing_store = 'apple' AND existing_tier IN ('plus', 'max')
     AND existing_store_txn_id IS NOT NULL
     AND btrim(existing_store_txn_id) <> ''
     AND NOT (p_environment = 'production'
              AND existing_store_txn_id = btrim(p_original_transaction_id))
     AND NOT EXISTS (
       SELECT 1 FROM public.apple_transaction_ownership o
       WHERE o.environment = 'production'
         AND o.original_transaction_id = existing_store_txn_id
         AND o.last_applied_tier IS NOT NULL
     ) THEN
    hist_tier := existing_tier;
    hist_txn_id := existing_store_txn_id;
    hist_expires_at := existing_expires_at;
  END IF;

  SELECT * INTO resolved FROM public.resolve_apple_entitlement(p_user_id);

  -- Sandbox projection only when no Production entitlement resolves; it
  -- never satisfies current_tier().
  IF resolved.tier = 'free' AND p_environment = 'sandbox' THEN
    resolved.tier := p_tier;
    resolved.store := 'apple-sandbox';
    resolved.store_txn_id := btrim(p_original_transaction_id);
    resolved.expires_at := incoming_expires_at;
  ELSIF resolved.tier = 'free' AND resolved.store_txn_id IS NULL THEN
    resolved.store_txn_id := btrim(p_original_transaction_id);
  END IF;

  -- Rewrite the projection only when resolution actually changes it, so a
  -- duplicate (or an unrelated chain expiring) leaves updated_at untouched.
  IF NOT existing_found
     OR existing_tier IS DISTINCT FROM resolved.tier
     OR existing_store IS DISTINCT FROM resolved.store
     OR existing_store_txn_id IS DISTINCT FROM resolved.store_txn_id
     OR existing_expires_at IS DISTINCT FROM resolved.expires_at
     OR existing_historical_tier IS DISTINCT FROM hist_tier
     OR existing_historical_txn_id IS DISTINCT FROM hist_txn_id
     OR existing_historical_expires_at IS DISTINCT FROM hist_expires_at THEN
    INSERT INTO public.entitlements (
      user_id, tier, store, store_txn_id, expires_at, updated_at,
      historical_tier, historical_store_txn_id, historical_expires_at
    ) VALUES (
      p_user_id, resolved.tier, resolved.store, resolved.store_txn_id,
      resolved.expires_at, now(),
      hist_tier, hist_txn_id, hist_expires_at
    )
    ON CONFLICT (user_id) DO UPDATE SET
      tier = EXCLUDED.tier,
      store = EXCLUDED.store,
      store_txn_id = EXCLUDED.store_txn_id,
      expires_at = EXCLUDED.expires_at,
      updated_at = EXCLUDED.updated_at,
      historical_tier = EXCLUDED.historical_tier,
      historical_store_txn_id = EXCLUDED.historical_store_txn_id,
      historical_expires_at = EXCLUDED.historical_expires_at;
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
