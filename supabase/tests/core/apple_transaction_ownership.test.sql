-- Strict Apple transaction ownership: ledger, RPC privileges, deletion lock,
-- Sandbox/Production isolation, and backfill preflight.
BEGIN;
INSERT INTO auth.users(id) VALUES
  ('aaaaaaaa-aaaa-aaaa-aaaa-aaaaaaaaaaaa'),
  ('bbbbbbbb-bbbb-bbbb-bbbb-bbbbbbbbbbbb'),
  ('cccccccc-cccc-cccc-cccc-cccccccccccc')
ON CONFLICT DO NOTHING;

DO $$
DECLARE result text;
BEGIN
  result := public.apply_apple_entitlement(
    'aaaaaaaa-aaaa-aaaa-aaaa-aaaaaaaaaaaa','com.example.app','production','orig-b3',
    'max',TIMESTAMPTZ '2030-01-01+00',true,'tx-b3',now());
  IF result <> 'applied' THEN RAISE EXCEPTION 'first claim: %',result; END IF;

  result := public.apply_apple_entitlement(
    'aaaaaaaa-aaaa-aaaa-aaaa-aaaaaaaaaaaa','com.example.app','production','orig-b3',
    'max',TIMESTAMPTZ '2030-01-01+00',true,'tx-b3',now());
  IF result <> 'duplicate' THEN RAISE EXCEPTION 'same owner duplicate: %',result; END IF;

  result := public.apply_apple_entitlement(
    'bbbbbbbb-bbbb-bbbb-bbbb-bbbbbbbbbbbb','com.example.app','production','orig-b3',
    'max',TIMESTAMPTZ '2030-01-01+00',true,'tx-b3',now());
  IF result <> 'ownership_conflict' THEN RAISE EXCEPTION 'different owner: %',result; END IF;
  IF EXISTS (SELECT 1 FROM public.entitlements WHERE user_id='bbbbbbbb-bbbb-bbbb-bbbb-bbbbbbbbbbbb') THEN
    RAISE EXCEPTION 'conflict wrote loser entitlement';
  END IF;
  IF NOT EXISTS (SELECT 1 FROM public.entitlements
                 WHERE user_id='aaaaaaaa-aaaa-aaaa-aaaa-aaaaaaaaaaaa' AND tier='max') THEN
    RAISE EXCEPTION 'conflict damaged owner entitlement';
  END IF;

  result := public.apply_apple_entitlement(
    'bbbbbbbb-bbbb-bbbb-bbbb-bbbbbbbbbbbb','com.example.app','production','orig-unknown',
    'max',TIMESTAMPTZ '2030-01-01+00',false,'tx-b3',now());
  IF result <> 'unknown_ownership' THEN RAISE EXCEPTION 'webhook unknown: %',result; END IF;

  result := public.apply_apple_entitlement(
    'aaaaaaaa-aaaa-aaaa-aaaa-aaaaaaaaaaaa','com.example.app','sandbox','orig-b3',
    'plus',TIMESTAMPTZ '2030-01-01+00',true,'tx-b3-sbx',now());
  IF result <> 'sandbox_over_production_blocked' THEN
    RAISE EXCEPTION 'sandbox over production: %',result;
  END IF;

  -- Same original id is a distinct Sandbox namespace for another account.
  result := public.apply_apple_entitlement(
    'bbbbbbbb-bbbb-bbbb-bbbb-bbbbbbbbbbbb','com.example.app','sandbox','orig-b3',
    'plus',TIMESTAMPTZ '2030-01-01+00',true,'tx-b3-sbx',now());
  IF result <> 'applied' THEN RAISE EXCEPTION 'sandbox namespace: %',result; END IF;
END $$;

-- current_tier never grants from a Sandbox row.
SELECT set_config('request.jwt.claim.sub','bbbbbbbb-bbbb-bbbb-bbbb-bbbbbbbbbbbb',true);
DO $$ BEGIN
  IF public.current_tier() <> 'free' THEN RAISE EXCEPTION 'sandbox granted current_tier'; END IF;
END $$;
SELECT set_config('request.jwt.claim.sub','aaaaaaaa-aaaa-aaaa-aaaa-aaaaaaaaaaaa',true);
DO $$ BEGIN
  IF public.current_tier() <> 'max' THEN RAISE EXCEPTION 'production current_tier lost'; END IF;
END $$;

-- Privileges: clients cannot execute RPC or read ledger; service_role can execute.
DO $$ BEGIN
  IF has_function_privilege('anon','public.apply_apple_entitlement(uuid,text,text,text,text,timestamptz,boolean,text,timestamptz,uuid,text)','EXECUTE')
     OR has_function_privilege('authenticated','public.apply_apple_entitlement(uuid,text,text,text,text,timestamptz,boolean,text,timestamptz,uuid,text)','EXECUTE') THEN
    RAISE EXCEPTION 'client can execute ownership RPC';
  END IF;
  IF NOT has_function_privilege('service_role','public.apply_apple_entitlement(uuid,text,text,text,text,timestamptz,boolean,text,timestamptz,uuid,text)','EXECUTE') THEN
    RAISE EXCEPTION 'service_role cannot execute ownership RPC';
  END IF;
  IF has_table_privilege('anon','public.apple_transaction_ownership','SELECT')
     OR has_table_privilege('authenticated','public.apple_transaction_ownership','SELECT') THEN
    RAISE EXCEPTION 'client can read ownership ledger';
  END IF;
END $$;


-- B4 ordering: stale observations cannot overwrite newer state, duplicate
-- delivery is a no-op, and revocation wins over a stale active replay.
DO $$
DECLARE result text; t0 timestamptz := now() + interval '1 hour';
BEGIN
  -- Renewal observed at t0+2h applies.
  result := public.apply_apple_entitlement(
    'aaaaaaaa-aaaa-aaaa-aaaa-aaaaaaaaaaaa','com.example.app','production','orig-b3',
    'max',TIMESTAMPTZ '2030-02-01+00',false,'tx-renew',t0 + interval '2 hours');
  IF result <> 'applied' THEN RAISE EXCEPTION 'renewal: %',result; END IF;
  -- Older expiration observation (t0+1h) arriving later is stale.
  result := public.apply_apple_entitlement(
    'aaaaaaaa-aaaa-aaaa-aaaa-aaaaaaaaaaaa','com.example.app','production','orig-b3',
    'free',NULL,false,'tx-old',t0 + interval '1 hour');
  IF result <> 'stale_event' THEN RAISE EXCEPTION 'stale expiry: %',result; END IF;
  IF NOT EXISTS (SELECT 1 FROM public.entitlements
                 WHERE user_id='aaaaaaaa-aaaa-aaaa-aaaa-aaaaaaaaaaaa' AND tier='max') THEN
    RAISE EXCEPTION 'stale expiry downgraded renewal';
  END IF;
  -- Duplicate renewal at a newer observation time: duplicate, no rewrite.
  result := public.apply_apple_entitlement(
    'aaaaaaaa-aaaa-aaaa-aaaa-aaaaaaaaaaaa','com.example.app','production','orig-b3',
    'max',TIMESTAMPTZ '2030-02-01+00',false,'tx-renew',t0 + interval '3 hours');
  IF result <> 'duplicate' THEN RAISE EXCEPTION 'duplicate renewal: %',result; END IF;
  -- Revocation observed at t0+4h applies; stale active replay cannot revive.
  result := public.apply_apple_entitlement(
    'aaaaaaaa-aaaa-aaaa-aaaa-aaaaaaaaaaaa','com.example.app','production','orig-b3',
    'free',NULL,false,'tx-renew',t0 + interval '4 hours');
  IF result <> 'applied' THEN RAISE EXCEPTION 'revocation: %',result; END IF;
  result := public.apply_apple_entitlement(
    'aaaaaaaa-aaaa-aaaa-aaaa-aaaaaaaaaaaa','com.example.app','production','orig-b3',
    'max',TIMESTAMPTZ '2030-02-01+00',true,'tx-renew',t0 + interval '3 hours');
  IF result <> 'stale_event' THEN RAISE EXCEPTION 'stale active after revoke: %',result; END IF;
  IF NOT EXISTS (SELECT 1 FROM public.entitlements
                 WHERE user_id='aaaaaaaa-aaaa-aaaa-aaaa-aaaaaaaaaaaa' AND tier='free') THEN
    RAISE EXCEPTION 'stale active revived revoked entitlement';
  END IF;
  -- Exactly one ownership row and one entitlement row after all duplicates.
  IF (SELECT count(*) FROM public.apple_transaction_ownership
      WHERE original_transaction_id='orig-b3' AND environment='production') <> 1 THEN
    RAISE EXCEPTION 'duplicate ownership rows';
  END IF;
  IF (SELECT count(*) FROM public.entitlements
      WHERE user_id='aaaaaaaa-aaaa-aaaa-aaaa-aaaaaaaaaaaa') <> 1 THEN
    RAISE EXCEPTION 'duplicate entitlement rows';
  END IF;
END $$;

-- B4-01: a duplicate against the ledger must repair the single per-user
-- entitlement row if another chain overwrote it, while a truly identical
-- duplicate must not rewrite the row or its updated_at.
DO $$
DECLARE
  result text;
  t0 timestamptz := now() + interval '1 hour';
  before_updated_at timestamptz;
  after_updated_at timestamptz;
BEGIN
  PERFORM set_config('request.jwt.claim.sub',
    'cccccccc-cccc-cccc-cccc-cccccccccccc', true);

  result := public.apply_apple_entitlement(
    'cccccccc-cccc-cccc-cccc-cccccccccccc','com.example.app','production','orig-b4-01',
    'max',TIMESTAMPTZ '2030-03-01+00',true,'tx-b4-01',t0);
  IF result <> 'applied' THEN RAISE EXCEPTION 'B4-01 first claim: %',result; END IF;
  IF public.current_tier() <> 'max' THEN
    RAISE EXCEPTION 'B4-01 first claim current_tier';
  END IF;

  SELECT updated_at INTO before_updated_at FROM public.entitlements
  WHERE user_id='cccccccc-cccc-cccc-cccc-cccccccccccc';
  result := public.apply_apple_entitlement(
    'cccccccc-cccc-cccc-cccc-cccccccccccc','com.example.app','production','orig-b4-01',
    'max',TIMESTAMPTZ '2030-03-01+00',true,'tx-b4-01',t0 + interval '1 hour');
  IF result <> 'duplicate' THEN RAISE EXCEPTION 'B4-01 identical duplicate: %',result; END IF;
  SELECT updated_at INTO after_updated_at FROM public.entitlements
  WHERE user_id='cccccccc-cccc-cccc-cccc-cccccccccccc';
  IF after_updated_at IS DISTINCT FROM before_updated_at THEN
    RAISE EXCEPTION 'B4-01 identical duplicate rewrote entitlement';
  END IF;

  -- D.2-B: another (Plus) chain must not downgrade the active Max chain.
  result := public.apply_apple_entitlement(
    'cccccccc-cccc-cccc-cccc-cccccccccccc','com.example.app','production','orig-b4-01-other',
    'plus',TIMESTAMPTZ '2030-04-01+00',true,'tx-b4-01-other',t0 + interval '2 hours');
  IF result <> 'applied' THEN RAISE EXCEPTION 'B4-01 other chain: %',result; END IF;
  IF public.current_tier() <> 'max' THEN
    RAISE EXCEPTION 'D.2-B other chain downgraded current_tier';
  END IF;

  -- Restoring the first chain is a ledger duplicate; projection already Max.
  result := public.apply_apple_entitlement(
    'cccccccc-cccc-cccc-cccc-cccccccccccc','com.example.app','production','orig-b4-01',
    'max',TIMESTAMPTZ '2030-03-01+00',true,'tx-b4-01',t0 + interval '3 hours');
  IF result <> 'duplicate' THEN RAISE EXCEPTION 'B4-01 repair duplicate: %',result; END IF;
  IF NOT EXISTS (SELECT 1 FROM public.entitlements
                 WHERE user_id='cccccccc-cccc-cccc-cccc-cccccccccccc'
                   AND tier='max' AND store='apple'
                   AND store_txn_id='orig-b4-01'
                   AND expires_at=TIMESTAMPTZ '2030-03-01+00') THEN
    RAISE EXCEPTION 'D.2-B duplicate lost Max entitlement row';
  END IF;
  IF public.current_tier() <> 'max' THEN
    RAISE EXCEPTION 'D.2-B duplicate lost Max current_tier';
  END IF;

  -- After repair, an identical duplicate is again a no-rewrite no-op.
  SELECT updated_at INTO before_updated_at FROM public.entitlements
  WHERE user_id='cccccccc-cccc-cccc-cccc-cccccccccccc';
  result := public.apply_apple_entitlement(
    'cccccccc-cccc-cccc-cccc-cccccccccccc','com.example.app','production','orig-b4-01',
    'max',TIMESTAMPTZ '2030-03-01+00',true,'tx-b4-01',t0 + interval '4 hours');
  IF result <> 'duplicate' THEN RAISE EXCEPTION 'B4-01 post-repair duplicate: %',result; END IF;
  SELECT updated_at INTO after_updated_at FROM public.entitlements
  WHERE user_id='cccccccc-cccc-cccc-cccc-cccccccccccc';
  IF after_updated_at IS DISTINCT FROM before_updated_at THEN
    RAISE EXCEPTION 'B4-01 post-repair duplicate rewrote entitlement';
  END IF;
END $$;

-- D.2-B cross-chain resolution: expiring/revoking one chain never removes
-- access from another eligible chain; all-expired resolves Free.
DO $$
DECLARE result text; t0 timestamptz := now() + interval '12 hours';
BEGIN
  PERFORM set_config('request.jwt.claim.sub',
    'cccccccc-cccc-cccc-cccc-cccccccccccc', true);
  -- Max chain expires; Plus chain (2030-04) still active.
  result := public.apply_apple_entitlement(
    'cccccccc-cccc-cccc-cccc-cccccccccccc','com.example.app','production','orig-b4-01',
    'free',NULL,false,'tx-b4-01',t0);
  IF result <> 'applied' THEN RAISE EXCEPTION 'D.2-B max expire: %',result; END IF;
  IF public.current_tier() <> 'plus' THEN
    RAISE EXCEPTION 'D.2-B expired Max removed Plus access';
  END IF;
  -- Plus chain revoked too; nothing eligible remains.
  result := public.apply_apple_entitlement(
    'cccccccc-cccc-cccc-cccc-cccccccccccc','com.example.app','production','orig-b4-01-other',
    'free',NULL,false,'tx-b4-01-other',t0 + interval '1 hour');
  IF result <> 'applied' THEN RAISE EXCEPTION 'D.2-B plus revoke: %',result; END IF;
  IF public.current_tier() <> 'free' THEN
    RAISE EXCEPTION 'D.2-B all chains ended but tier paid';
  END IF;
  -- Resolver RPC is service-role only.
  IF has_function_privilege('authenticated',
       'public.resolve_apple_entitlement(uuid)','EXECUTE')
     OR has_function_privilege('anon',
       'public.resolve_apple_entitlement(uuid)','EXECUTE') THEN
    RAISE EXCEPTION 'D.2-B client can execute resolver';
  END IF;
END $$;

-- D.2-B historical preservation: paid row with no applied ledger state is
-- not erased by an unrelated chain, and stops being preserved once its own
-- chain is observed expired.
INSERT INTO auth.users(id) VALUES ('dddddddd-dddd-dddd-dddd-dddddddddddd')
ON CONFLICT DO NOTHING;
INSERT INTO public.entitlements(user_id,tier,store,store_txn_id,expires_at)
VALUES ('dddddddd-dddd-dddd-dddd-dddddddddddd','max','apple','orig-historical',
        TIMESTAMPTZ '2030-01-01+00')
ON CONFLICT (user_id) DO UPDATE SET tier='max',store='apple',
  store_txn_id='orig-historical',expires_at=TIMESTAMPTZ '2030-01-01+00';
DO $$
DECLARE result text;
BEGIN
  PERFORM set_config('request.jwt.claim.sub',
    'dddddddd-dddd-dddd-dddd-dddddddddddd', true);
  result := public.apply_apple_entitlement(
    'dddddddd-dddd-dddd-dddd-dddddddddddd','com.example.app','production','orig-unrelated',
    'free',NULL,true,'tx-unrelated',now());
  IF result <> 'applied' THEN RAISE EXCEPTION 'D.2-B historical unrelated: %',result; END IF;
  IF public.current_tier() <> 'max' THEN
    RAISE EXCEPTION 'D.2-B unrelated chain erased historical Max';
  END IF;
  result := public.apply_apple_entitlement(
    'dddddddd-dddd-dddd-dddd-dddddddddddd','com.example.app','production','orig-historical',
    'free',NULL,true,'tx-historical',now() + interval '1 minute');
  IF result <> 'applied' THEN RAISE EXCEPTION 'D.2-B historical observed: %',result; END IF;
  IF public.current_tier() <> 'free' THEN
    RAISE EXCEPTION 'D.2-B observed-expired historical chain still grants';
  END IF;
END $$;

-- D.2-B historical candidate independent storage: a longer historical
-- Plus must survive a shorter Max chain overwriting the projection, and
-- fall back to Plus when Max ends; same-tier lifetime (null expiry) must
-- survive a shorter same-tier chain.
INSERT INTO auth.users(id) VALUES
  ('eeeeeeee-eeee-eeee-eeee-eeeeeeeeeeee'),
  ('ffffffff-ffff-ffff-ffff-ffffffffffff')
ON CONFLICT DO NOTHING;
INSERT INTO public.entitlements(user_id,tier,store,store_txn_id,expires_at)
VALUES ('eeeeeeee-eeee-eeee-eeee-eeeeeeeeeeee','plus','apple','orig-hist-plus-long',
        TIMESTAMPTZ '2031-01-01+00'),
       ('ffffffff-ffff-ffff-ffff-ffffffffffff','plus','apple','orig-hist-plus-life',
        NULL)
ON CONFLICT (user_id) DO UPDATE SET tier=EXCLUDED.tier,store='apple',
  store_txn_id=EXCLUDED.store_txn_id,expires_at=EXCLUDED.expires_at,
  historical_tier=NULL,historical_store_txn_id=NULL,historical_expires_at=NULL;
DO $$
DECLARE result text;
BEGIN
  PERFORM set_config('request.jwt.claim.sub',
    'eeeeeeee-eeee-eeee-eeee-eeeeeeeeeeee', true);
  result := public.apply_apple_entitlement(
    'eeeeeeee-eeee-eeee-eeee-eeeeeeeeeeee','com.example.app','production','orig-max-short',
    'max',TIMESTAMPTZ '2030-06-01+00',true,'tx-max-short',now());
  IF result <> 'applied' THEN RAISE EXCEPTION 'D.2-B hist-plus max-short: %',result; END IF;
  IF public.current_tier() <> 'max' THEN
    RAISE EXCEPTION 'D.2-B shorter Max did not outrank historical Plus';
  END IF;
  IF NOT EXISTS (SELECT 1 FROM public.entitlements
                 WHERE user_id='eeeeeeee-eeee-eeee-eeee-eeeeeeeeeeee'
                   AND tier='max' AND store_txn_id='orig-max-short'
                   AND historical_tier='plus'
                   AND historical_store_txn_id='orig-hist-plus-long'
                   AND historical_expires_at=TIMESTAMPTZ '2031-01-01+00') THEN
    RAISE EXCEPTION 'D.2-B historical Plus not stored independently';
  END IF;
  result := public.apply_apple_entitlement(
    'eeeeeeee-eeee-eeee-eeee-eeeeeeeeeeee','com.example.app','production','orig-max-short',
    'free',NULL,false,'tx-max-short',now() + interval '1 minute');
  IF result <> 'applied' THEN RAISE EXCEPTION 'D.2-B max-short expire: %',result; END IF;
  IF public.current_tier() <> 'plus' THEN
    RAISE EXCEPTION 'D.2-B no fallback to historical Plus after Max expiry';
  END IF;
  IF NOT EXISTS (SELECT 1 FROM public.entitlements
                 WHERE user_id='eeeeeeee-eeee-eeee-eeee-eeeeeeeeeeee'
                   AND tier='plus' AND store_txn_id='orig-hist-plus-long'
                   AND expires_at=TIMESTAMPTZ '2031-01-01+00') THEN
    RAISE EXCEPTION 'D.2-B fallback projection is not historical Plus';
  END IF;

  PERFORM set_config('request.jwt.claim.sub',
    'ffffffff-ffff-ffff-ffff-ffffffffffff', true);
  result := public.apply_apple_entitlement(
    'ffffffff-ffff-ffff-ffff-ffffffffffff','com.example.app','production','orig-plus-short',
    'plus',TIMESTAMPTZ '2030-06-01+00',true,'tx-plus-short',now());
  IF result <> 'applied' THEN RAISE EXCEPTION 'D.2-B hist-life plus-short: %',result; END IF;
  IF NOT EXISTS (SELECT 1 FROM public.entitlements
                 WHERE user_id='ffffffff-ffff-ffff-ffff-ffffffffffff'
                   AND tier='plus' AND expires_at IS NULL
                   AND historical_tier='plus'
                   AND historical_store_txn_id='orig-hist-plus-life'
                   AND historical_expires_at IS NULL) THEN
    RAISE EXCEPTION 'D.2-B same-tier lifetime historical Plus not preserved';
  END IF;
  result := public.apply_apple_entitlement(
    'ffffffff-ffff-ffff-ffff-ffffffffffff','com.example.app','production','orig-plus-short',
    'free',NULL,false,'tx-plus-short',now() + interval '1 minute');
  IF result <> 'applied' THEN RAISE EXCEPTION 'D.2-B plus-short expire: %',result; END IF;
  IF public.current_tier() <> 'plus' THEN
    RAISE EXCEPTION 'D.2-B lifetime historical Plus lost after same-tier expiry';
  END IF;
END $$;

-- Account deletion preserves the lock as NULL and NULL never reclaims.
DELETE FROM auth.users WHERE id='aaaaaaaa-aaaa-aaaa-aaaa-aaaaaaaaaaaa';
DO $$
DECLARE result text;
BEGIN
  IF NOT EXISTS (SELECT 1 FROM public.apple_transaction_ownership
                 WHERE bundle_id='com.example.app' AND environment='production'
                   AND original_transaction_id='orig-b3' AND user_id IS NULL) THEN
    RAISE EXCEPTION 'deletion released ownership';
  END IF;
  result := public.apply_apple_entitlement(
    'bbbbbbbb-bbbb-bbbb-bbbb-bbbbbbbbbbbb','com.example.app','production','orig-b3',
    'max',TIMESTAMPTZ '2030-01-01+00',true,'tx-b3',now());
  IF result <> 'ownership_conflict' THEN RAISE EXCEPTION 'NULL owner reclaim: %',result; END IF;
END $$;

-- Backfill preflight refuses ambiguous historical rows (bundle not stored).
DO $$ BEGIN
  BEGIN
    PERFORM public.apple_ownership_backfill_preflight();
    RAISE EXCEPTION 'preflight accepted ambiguous historical rows';
  EXCEPTION WHEN raise_exception THEN
    IF SQLERRM NOT LIKE 'apple ownership backfill%' THEN RAISE; END IF;
  END;
END $$;

-- B4-02 verified-notification dedupe: same UUID+hash is idempotent and
-- still repairs; same UUID with different hash conflicts without mutation;
-- ledger is not client-readable.
DO $$
DECLARE result text; h1 text := repeat('a',64); h2 text := repeat('b',64);
  u uuid := '9ad56bd2-0bc6-42e0-af24-fd996d87a1e6';
BEGIN
  result := public.apply_apple_entitlement(
    'bbbbbbbb-bbbb-bbbb-bbbb-bbbbbbbbbbbb','com.example.app','production','orig-b402',
    'max',TIMESTAMPTZ '2030-01-01+00',true,'tx-b402',now(),u,h1);
  IF result <> 'applied' THEN RAISE EXCEPTION 'B4-02 first: %',result; END IF;
  result := public.apply_apple_entitlement(
    'bbbbbbbb-bbbb-bbbb-bbbb-bbbbbbbbbbbb','com.example.app','production','orig-b402',
    'max',TIMESTAMPTZ '2030-01-01+00',false,'tx-b402',now()+interval '1 minute',u,h1);
  IF result <> 'duplicate' THEN RAISE EXCEPTION 'B4-02 duplicate: %',result; END IF;
  result := public.apply_apple_entitlement(
    'bbbbbbbb-bbbb-bbbb-bbbb-bbbbbbbbbbbb','com.example.app','production','orig-b402',
    'free',NULL,false,'tx-b402',now()+interval '2 minutes',u,h2);
  IF result <> 'notification_conflict' THEN RAISE EXCEPTION 'B4-02 hash conflict: %',result; END IF;
  IF (SELECT tier FROM public.entitlements
      WHERE user_id='bbbbbbbb-bbbb-bbbb-bbbb-bbbbbbbbbbbb') <> 'max' THEN
    RAISE EXCEPTION 'B4-02 conflict mutated entitlement';
  END IF;
  IF (SELECT count(*) FROM public.apple_notification_events
      WHERE notification_uuid=u) <> 1 THEN
    RAISE EXCEPTION 'B4-02 ledger rows';
  END IF;
END $$;

-- Residual: a verified Production free observation of the historical
-- candidate's own chain retires it even when ownership is unknown (webhook,
-- no claim) or locked to another account (conflict), without creating or
-- transferring ownership. Paid and Sandbox observations do not retire it.
INSERT INTO auth.users(id) VALUES
  ('11111111-1111-1111-1111-111111111111'),
  ('22222222-2222-2222-2222-222222222222'),
  ('33333333-3333-3333-3333-333333333333'),
  ('44444444-4444-4444-4444-444444444444'),
  ('55555555-5555-5555-5555-555555555555'),
  ('66666666-6666-6666-6666-666666666666'),
  ('77777777-7777-7777-7777-777777777777'),
  ('88888888-8888-8888-8888-888888888888'),
  ('99999999-9999-9999-9999-999999999999')
ON CONFLICT DO NOTHING;
DO $$
DECLARE result text; t0 timestamptz := now() + interval '1 hour';
BEGIN
  -- Unknown free retires; the remaining eligible Plus chain takes over and
  -- no ownership row is created for the historical chain.
  PERFORM set_config('request.jwt.claim.sub',
    '11111111-1111-1111-1111-111111111111', true);
  result := public.apply_apple_entitlement(
    '11111111-1111-1111-1111-111111111111','com.example.app','production','orig-active-plus',
    'plus',TIMESTAMPTZ '2030-01-01+00',true,'tx-active-plus',now());
  IF result <> 'applied' THEN RAISE EXCEPTION 'residual active plus: %',result; END IF;
  UPDATE public.entitlements SET
    historical_tier='max',historical_store_txn_id='orig-hist-unknown',
    historical_expires_at=TIMESTAMPTZ '2031-01-01+00'
  WHERE user_id='11111111-1111-1111-1111-111111111111';
  IF public.current_tier() <> 'max' THEN
    RAISE EXCEPTION 'residual historical Max not preserved before observation';
  END IF;
  result := public.apply_apple_entitlement(
    '11111111-1111-1111-1111-111111111111','com.example.app','production','orig-hist-unknown',
    'free',NULL,false,'tx-hist-unknown',now() + interval '1 minute');
  IF result <> 'unknown_ownership' THEN
    RAISE EXCEPTION 'residual unknown free outcome: %',result;
  END IF;
  IF public.current_tier() <> 'plus' THEN
    RAISE EXCEPTION 'residual unknown free did not retire historical Max';
  END IF;
  IF NOT EXISTS (SELECT 1 FROM public.entitlements
                 WHERE user_id='11111111-1111-1111-1111-111111111111'
                   AND tier='plus' AND store_txn_id='orig-active-plus'
                   AND historical_tier IS NULL
                   AND historical_store_txn_id IS NULL
                   AND historical_expires_at IS NULL) THEN
    RAISE EXCEPTION 'residual unknown free projection/candidate not retired';
  END IF;
  IF EXISTS (SELECT 1 FROM public.apple_transaction_ownership
             WHERE original_transaction_id='orig-hist-unknown') THEN
    RAISE EXCEPTION 'residual unknown free claimed ownership';
  END IF;

  -- Unknown paid does not retire: the paid state cannot be applied without
  -- ownership, so preservation stands.
  PERFORM set_config('request.jwt.claim.sub',
    '22222222-2222-2222-2222-222222222222', true);
  INSERT INTO public.entitlements(user_id,tier,store,store_txn_id,expires_at,
    historical_tier,historical_store_txn_id,historical_expires_at)
  VALUES ('22222222-2222-2222-2222-222222222222','max','apple','orig-hist-paid',
    TIMESTAMPTZ '2031-01-01+00','max','orig-hist-paid',TIMESTAMPTZ '2031-01-01+00');
  result := public.apply_apple_entitlement(
    '22222222-2222-2222-2222-222222222222','com.example.app','production','orig-hist-paid',
    'max',TIMESTAMPTZ '2031-01-01+00',false,'tx-hist-paid',now());
  IF result <> 'unknown_ownership' THEN
    RAISE EXCEPTION 'residual unknown paid outcome: %',result;
  END IF;
  IF public.current_tier() <> 'max' THEN
    RAISE EXCEPTION 'residual unknown paid retired historical Max';
  END IF;

  -- Conflict: chain locked to another account. Paid does not retire, a
  -- stale free observation does not retire, a fresh free observation does,
  -- and the owner's ledger row is untouched throughout.
  result := public.apply_apple_entitlement(
    '33333333-3333-3333-3333-333333333333','com.example.app','production','orig-hist-conflict',
    'max',TIMESTAMPTZ '2030-01-01+00',true,'tx-hist-conflict',t0);
  IF result <> 'applied' THEN RAISE EXCEPTION 'residual conflict owner claim: %',result; END IF;
  INSERT INTO public.entitlements(user_id,tier,store,store_txn_id,expires_at,
    historical_tier,historical_store_txn_id,historical_expires_at)
  VALUES ('44444444-4444-4444-4444-444444444444','max','apple','orig-hist-conflict',
    TIMESTAMPTZ '2031-01-01+00','max','orig-hist-conflict',TIMESTAMPTZ '2031-01-01+00'),
         ('55555555-5555-5555-5555-555555555555','max','apple','orig-hist-conflict',
    TIMESTAMPTZ '2031-01-01+00','max','orig-hist-conflict',TIMESTAMPTZ '2031-01-01+00');
  PERFORM set_config('request.jwt.claim.sub',
    '55555555-5555-5555-5555-555555555555', true);
  result := public.apply_apple_entitlement(
    '55555555-5555-5555-5555-555555555555','com.example.app','production','orig-hist-conflict',
    'max',TIMESTAMPTZ '2031-01-01+00',false,'tx-hist-conflict',t0 + interval '1 minute');
  IF result <> 'ownership_conflict' THEN
    RAISE EXCEPTION 'residual conflict paid outcome: %',result;
  END IF;
  IF NOT EXISTS (SELECT 1 FROM public.entitlements
                 WHERE user_id='55555555-5555-5555-5555-555555555555'
                   AND historical_tier='max'
                   AND historical_store_txn_id='orig-hist-conflict') THEN
    RAISE EXCEPTION 'residual conflict paid retired historical Max';
  END IF;
  PERFORM set_config('request.jwt.claim.sub',
    '44444444-4444-4444-4444-444444444444', true);
  result := public.apply_apple_entitlement(
    '44444444-4444-4444-4444-444444444444','com.example.app','production','orig-hist-conflict',
    'free',NULL,false,'tx-hist-conflict',t0 - interval '1 minute');
  IF result <> 'ownership_conflict' THEN
    RAISE EXCEPTION 'residual conflict stale free outcome: %',result;
  END IF;
  IF NOT EXISTS (SELECT 1 FROM public.entitlements
                 WHERE user_id='44444444-4444-4444-4444-444444444444'
                   AND historical_tier='max'
                   AND historical_store_txn_id='orig-hist-conflict') THEN
    RAISE EXCEPTION 'residual conflict stale free retired historical Max';
  END IF;
  result := public.apply_apple_entitlement(
    '44444444-4444-4444-4444-444444444444','com.example.app','production','orig-hist-conflict',
    'free',NULL,false,'tx-hist-conflict',t0 + interval '1 minute');
  IF result <> 'ownership_conflict' THEN
    RAISE EXCEPTION 'residual conflict free outcome: %',result;
  END IF;
  IF public.current_tier() <> 'free' THEN
    RAISE EXCEPTION 'residual conflict free did not retire historical Max';
  END IF;
  IF NOT EXISTS (SELECT 1 FROM public.apple_transaction_ownership
                 WHERE bundle_id='com.example.app' AND environment='production'
                   AND original_transaction_id='orig-hist-conflict'
                   AND user_id='33333333-3333-3333-3333-333333333333'
                   AND last_applied_tier='max') THEN
    RAISE EXCEPTION 'residual conflict retirement touched owner ledger';
  END IF;

  -- Conflict where the locking ledger row has no applied state yet (e.g.
  -- backfilled ownership): the candidate still grants, and a fresh free
  -- observation retires it to free.
  INSERT INTO public.apple_transaction_ownership(
    bundle_id,environment,original_transaction_id,user_id)
  VALUES ('com.example.app','production','orig-hist-conflict-null',
    '33333333-3333-3333-3333-333333333333');
  INSERT INTO public.entitlements(user_id,tier,store,store_txn_id,expires_at,
    historical_tier,historical_store_txn_id,historical_expires_at)
  VALUES ('99999999-9999-9999-9999-999999999999','max','apple',
    'orig-hist-conflict-null',TIMESTAMPTZ '2031-01-01+00','max',
    'orig-hist-conflict-null',TIMESTAMPTZ '2031-01-01+00');
  PERFORM set_config('request.jwt.claim.sub',
    '99999999-9999-9999-9999-999999999999', true);
  IF public.current_tier() <> 'max' THEN
    RAISE EXCEPTION 'residual null-applied conflict candidate not preserved';
  END IF;
  result := public.apply_apple_entitlement(
    '99999999-9999-9999-9999-999999999999','com.example.app','production',
    'orig-hist-conflict-null','free',NULL,false,'tx-hist-conflict-null',now());
  IF result <> 'ownership_conflict' THEN
    RAISE EXCEPTION 'residual null-applied conflict free outcome: %',result;
  END IF;
  IF public.current_tier() <> 'free' THEN
    RAISE EXCEPTION 'residual null-applied conflict free did not retire';
  END IF;

  -- Sandbox never retires a Production candidate, paid or free.
  PERFORM set_config('request.jwt.claim.sub',
    '66666666-6666-6666-6666-666666666666', true);
  INSERT INTO public.entitlements(user_id,tier,store,store_txn_id,expires_at,
    historical_tier,historical_store_txn_id,historical_expires_at)
  VALUES ('66666666-6666-6666-6666-666666666666','max','apple','orig-hist-sandbox',
    TIMESTAMPTZ '2031-01-01+00','max','orig-hist-sandbox',TIMESTAMPTZ '2031-01-01+00');
  result := public.apply_apple_entitlement(
    '66666666-6666-6666-6666-666666666666','com.example.app','sandbox','orig-hist-sandbox',
    'free',NULL,false,'tx-hist-sandbox',now());
  IF result <> 'sandbox_over_production_blocked' THEN
    RAISE EXCEPTION 'residual sandbox free outcome: %',result;
  END IF;
  IF public.current_tier() <> 'max' THEN
    RAISE EXCEPTION 'residual sandbox free retired historical Max';
  END IF;
  -- Even when the candidate has expired (nothing blocks the Sandbox path),
  -- a Sandbox free observation leaves the stored candidate alone.
  INSERT INTO public.entitlements(user_id,tier,store,store_txn_id,expires_at,
    historical_tier,historical_store_txn_id,historical_expires_at)
  VALUES ('77777777-7777-7777-7777-777777777777','max','apple','orig-hist-sandbox-expired',
    TIMESTAMPTZ '2021-01-01+00','max','orig-hist-sandbox-expired',
    TIMESTAMPTZ '2021-01-01+00');
  result := public.apply_apple_entitlement(
    '77777777-7777-7777-7777-777777777777','com.example.app','sandbox',
    'orig-hist-sandbox-expired','free',NULL,false,'tx-hist-sandbox-expired',now());
  IF result <> 'unknown_ownership' THEN
    RAISE EXCEPTION 'residual sandbox expired outcome: %',result;
  END IF;
  IF NOT EXISTS (SELECT 1 FROM public.entitlements
                 WHERE user_id='77777777-7777-7777-7777-777777777777'
                   AND historical_tier='max'
                   AND historical_store_txn_id='orig-hist-sandbox-expired') THEN
    RAISE EXCEPTION 'residual sandbox free retired stored candidate';
  END IF;

  -- Projection-only candidate (historical columns not yet captured) also
  -- retires on an unknown Production free observation.
  PERFORM set_config('request.jwt.claim.sub',
    '88888888-8888-8888-8888-888888888888', true);
  INSERT INTO public.entitlements(user_id,tier,store,store_txn_id,expires_at)
  VALUES ('88888888-8888-8888-8888-888888888888','max','apple','orig-hist-projection',
    TIMESTAMPTZ '2031-01-01+00');
  IF public.current_tier() <> 'max' THEN
    RAISE EXCEPTION 'residual projection candidate not preserved';
  END IF;
  result := public.apply_apple_entitlement(
    '88888888-8888-8888-8888-888888888888','com.example.app','production',
    'orig-hist-projection','free',NULL,false,'tx-hist-projection',now());
  IF result <> 'unknown_ownership' THEN
    RAISE EXCEPTION 'residual projection unknown free outcome: %',result;
  END IF;
  IF public.current_tier() <> 'free' THEN
    RAISE EXCEPTION 'residual projection candidate still grants after free observation';
  END IF;

  -- Retirement helper is service-role only.
  IF has_function_privilege('anon',
       'public.retire_historical_apple_candidate(uuid,text)','EXECUTE')
     OR has_function_privilege('authenticated',
       'public.retire_historical_apple_candidate(uuid,text)','EXECUTE')
     OR NOT has_function_privilege('service_role',
       'public.retire_historical_apple_candidate(uuid,text)','EXECUTE') THEN
    RAISE EXCEPTION 'residual retirement helper privileges';
  END IF;
END $$;

ROLLBACK;
