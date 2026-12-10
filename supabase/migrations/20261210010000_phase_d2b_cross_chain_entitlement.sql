-- Cross-chain Apple entitlement resolution (Phase D.2-B).
--
-- The ownership ledger already stores verified per-chain state
-- (last_applied_tier / last_applied_expires_at / watermark). Before this
-- migration apply_apple_entitlement copied the incoming chain straight into
-- the single per-user entitlements row, so a valid expired/revoked event on
-- chain A could downgrade a user still paid through chain B (D1-06), and a
-- Max chain expiring sooner than a Plus chain hid the Plus access once the
-- Max expiry passed. The effective tier is now resolved from ALL eligible
-- verified Production chains owned by the user (Max outranks Plus; expiry
-- only breaks ties within a tier), atomically with the per-chain update,
-- and current_tier() resolves dynamically so passage of time alone moves
-- Max -> Plus -> Free correctly. Sandbox chains never grant Production
-- access. A historical paid entitlement row whose chain has no applied
-- ledger state (bundle identity unresolved, see B3) is preserved in
-- dedicated historical_* columns, independent of the projection row, so a
-- shorter-lived higher (or same) tier chain cannot erase a longer-lived
-- historical candidate: when that chain ends, resolution falls back to
-- the historical tier until its own expiry (null = lifetime). It stops
-- being preserved once that chain itself is observed. No bundle is guessed.
--
-- D.2-B: gói hiệu lực được giải từ mọi chain Production đã verify của user,
-- không phải chain ghi cuối cùng; chain hết hạn/thu hồi không hạ gói của
-- chain còn trả phí. Dòng lịch sử chưa rõ bundle được giữ nguyên, không đoán.

-- Independent storage for the historical candidate: the entitlements row
-- doubles as the resolved projection, so keeping the candidate only there
-- lost it whenever another chain outranked it. Backfilled from the current
-- projection only where that chain has no applied ledger state.
ALTER TABLE public.entitlements
  ADD COLUMN IF NOT EXISTS historical_tier TEXT
    CHECK (historical_tier IN ('plus', 'max')),
  ADD COLUMN IF NOT EXISTS historical_store_txn_id TEXT
    CHECK (historical_store_txn_id IS NULL
           OR btrim(historical_store_txn_id) <> ''),
  ADD COLUMN IF NOT EXISTS historical_expires_at TIMESTAMPTZ;

UPDATE public.entitlements e
SET historical_tier = e.tier,
    historical_store_txn_id = e.store_txn_id,
    historical_expires_at = e.expires_at
WHERE e.store = 'apple'
  AND e.tier IN ('plus', 'max')
  AND e.store_txn_id IS NOT NULL AND btrim(e.store_txn_id) <> ''
  AND e.historical_tier IS NULL
  AND NOT EXISTS (
    SELECT 1 FROM public.apple_transaction_ownership o
    WHERE o.environment = 'production'
      AND o.original_transaction_id = e.store_txn_id
      AND o.last_applied_tier IS NOT NULL
  );

-- Canonical resolver over verified per-chain state. Service-role only;
-- current_tier() (SECURITY DEFINER) is the authenticated read path.
CREATE OR REPLACE FUNCTION public.resolve_apple_entitlement(p_user_id UUID)
RETURNS TABLE (tier TEXT, store TEXT, store_txn_id TEXT, expires_at TIMESTAMPTZ)
LANGUAGE plpgsql
STABLE
SECURITY DEFINER
SET search_path = public
AS $$
DECLARE
  chain RECORD;
  existing RECORD;
BEGIN
  SELECT o.last_applied_tier AS t, o.original_transaction_id AS txn,
         o.last_applied_expires_at AS exp
    INTO chain
  FROM public.apple_transaction_ownership o
  WHERE o.user_id = p_user_id
    AND o.environment = 'production'
    AND o.last_applied_tier IN ('plus', 'max')
    AND (o.last_applied_expires_at IS NULL OR o.last_applied_expires_at > now())
  ORDER BY CASE o.last_applied_tier WHEN 'max' THEN 2 ELSE 1 END DESC,
           o.last_applied_expires_at DESC NULLS FIRST,
           o.bundle_id, o.original_transaction_id
  LIMIT 1;
  -- chain may be NULL; historical candidate below can still outrank it.

  -- Historical preservation: a paid Production projection whose chain has
  -- no applied ledger state cannot be confidently resolved (bundle was
  -- never stored); keep it until that chain itself is observed.
  SELECT e.tier AS t, e.store AS s, e.store_txn_id AS txn, e.expires_at AS exp,
         e.historical_tier AS ht, e.historical_store_txn_id AS htxn,
         e.historical_expires_at AS hexp
    INTO existing
  FROM public.entitlements e
  WHERE e.user_id = p_user_id;
  -- Captured candidate wins over the (possibly overwritten) projection.
  IF FOUND AND existing.ht IN ('plus', 'max')
     AND existing.htxn IS NOT NULL AND btrim(existing.htxn) <> '' THEN
    existing.t := existing.ht;
    existing.s := 'apple';
    existing.txn := existing.htxn;
    existing.exp := existing.hexp;
  END IF;
  IF FOUND AND existing.s = 'apple' AND existing.t IN ('plus', 'max')
     AND (existing.exp IS NULL OR existing.exp > now())
     AND NOT EXISTS (
       SELECT 1 FROM public.apple_transaction_ownership o
       WHERE o.environment = 'production'
         AND o.original_transaction_id = existing.txn
         AND o.last_applied_tier IS NOT NULL
     )
     AND (chain.t IS NULL
          OR CASE existing.t WHEN 'max' THEN 2 ELSE 1 END
             > CASE chain.t WHEN 'max' THEN 2 ELSE 1 END
          OR (existing.t = chain.t
              AND COALESCE(existing.exp, 'infinity'::timestamptz)
                  > COALESCE(chain.exp, 'infinity'::timestamptz))) THEN
    RETURN QUERY SELECT existing.t, existing.s, existing.txn, existing.exp;
    RETURN;
  END IF;
  IF chain.t IS NOT NULL THEN
    RETURN QUERY SELECT chain.t, 'apple'::text, chain.txn, chain.exp;
    RETURN;
  END IF;

  RETURN QUERY SELECT 'free'::text, 'apple'::text, NULL::text, NULL::timestamptz;
END;
$$;

REVOKE EXECUTE ON FUNCTION public.resolve_apple_entitlement(UUID)
  FROM PUBLIC, anon, authenticated;
GRANT EXECUTE ON FUNCTION public.resolve_apple_entitlement(UUID) TO service_role;

-- Dynamic resolution: expiry passage alone must not strand a longer chain.
CREATE OR REPLACE FUNCTION public.current_tier()
RETURNS TEXT
LANGUAGE sql
STABLE
SECURITY DEFINER
SET search_path = public
AS $$
  SELECT COALESCE(
    (SELECT tier FROM public.resolve_apple_entitlement(auth.uid())),
    'free');
$$;

REVOKE EXECUTE ON FUNCTION public.current_tier() FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.current_tier() TO authenticated;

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
    RETURN 'unknown_ownership';
  END IF;
  IF ledger.user_id IS DISTINCT FROM p_user_id THEN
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
