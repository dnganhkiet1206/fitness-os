-- Strict Apple transaction ownership: ledger, RPC privileges, deletion lock,
-- Sandbox/Production isolation, and backfill preflight.
BEGIN;
INSERT INTO auth.users(id) VALUES
  ('aaaaaaaa-aaaa-aaaa-aaaa-aaaaaaaaaaaa'),
  ('bbbbbbbb-bbbb-bbbb-bbbb-bbbbbbbbbbbb')
ON CONFLICT DO NOTHING;

DO $$
DECLARE result text;
BEGIN
  result := public.apply_apple_entitlement(
    'aaaaaaaa-aaaa-aaaa-aaaa-aaaaaaaaaaaa','com.example.app','production','orig-b3',
    'max',now()+interval '30 days',true);
  IF result <> 'applied' THEN RAISE EXCEPTION 'first claim: %',result; END IF;

  result := public.apply_apple_entitlement(
    'aaaaaaaa-aaaa-aaaa-aaaa-aaaaaaaaaaaa','com.example.app','production','orig-b3',
    'max',now()+interval '30 days',true);
  IF result <> 'applied' THEN RAISE EXCEPTION 'same owner: %',result; END IF;

  result := public.apply_apple_entitlement(
    'bbbbbbbb-bbbb-bbbb-bbbb-bbbbbbbbbbbb','com.example.app','production','orig-b3',
    'max',now()+interval '30 days',true);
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
    'max',now()+interval '30 days',false);
  IF result <> 'unknown_ownership' THEN RAISE EXCEPTION 'webhook unknown: %',result; END IF;

  result := public.apply_apple_entitlement(
    'aaaaaaaa-aaaa-aaaa-aaaa-aaaaaaaaaaaa','com.example.app','sandbox','orig-b3',
    'plus',now()+interval '30 days',true);
  IF result <> 'sandbox_over_production_blocked' THEN
    RAISE EXCEPTION 'sandbox over production: %',result;
  END IF;

  -- Same original id is a distinct Sandbox namespace for another account.
  result := public.apply_apple_entitlement(
    'bbbbbbbb-bbbb-bbbb-bbbb-bbbbbbbbbbbb','com.example.app','sandbox','orig-b3',
    'plus',now()+interval '30 days',true);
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
  IF has_function_privilege('anon','public.apply_apple_entitlement(uuid,text,text,text,text,timestamptz,boolean)','EXECUTE')
     OR has_function_privilege('authenticated','public.apply_apple_entitlement(uuid,text,text,text,text,timestamptz,boolean)','EXECUTE') THEN
    RAISE EXCEPTION 'client can execute ownership RPC';
  END IF;
  IF NOT has_function_privilege('service_role','public.apply_apple_entitlement(uuid,text,text,text,text,timestamptz,boolean)','EXECUTE') THEN
    RAISE EXCEPTION 'service_role cannot execute ownership RPC';
  END IF;
  IF has_table_privilege('anon','public.apple_transaction_ownership','SELECT')
     OR has_table_privilege('authenticated','public.apple_transaction_ownership','SELECT') THEN
    RAISE EXCEPTION 'client can read ownership ledger';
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
    'max',now()+interval '30 days',true);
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

ROLLBACK;
