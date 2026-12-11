-- Phase D.2-A credits reservation/accounting.
\set ON_ERROR_STOP 1
BEGIN;
INSERT INTO auth.users (id) VALUES
  ('d2000000-0000-4000-8000-000000000001'),
  ('d2000000-0000-4000-8000-000000000002')
ON CONFLICT DO NOTHING;

CREATE OR REPLACE FUNCTION pg_temp.who(u text) RETURNS void LANGUAGE sql AS
  $$ SELECT set_config('request.jwt.claim.sub', u, false),
            set_config('request.jwt.claim.role', 'authenticated', false) $$;
GRANT EXECUTE ON ALL FUNCTIONS IN SCHEMA pg_temp TO authenticated, anon;

SET ROLE service_role;
INSERT INTO public.ai_credits (user_id, tokens_remaining, tokens_reserved) VALUES
  ('d2000000-0000-4000-8000-000000000001', 40000, 0),
  ('d2000000-0000-4000-8000-000000000002', 40000, 0)
ON CONFLICT (user_id) DO UPDATE SET tokens_remaining = EXCLUDED.tokens_remaining,
  tokens_reserved = 0;
INSERT INTO public.ai_usage (user_id, day, kind, calls) VALUES
  ('d2000000-0000-4000-8000-000000000001', (now() AT TIME ZONE 'utc')::date, 'ai-coach', 60),
  ('d2000000-0000-4000-8000-000000000002', (now() AT TIME ZONE 'utc')::date, 'ai-coach', 60)
ON CONFLICT (user_id, day, kind) DO UPDATE SET calls = EXCLUDED.calls, tokens = 0, overage_tokens = 0;
RESET ROLE;

DO $$
DECLARE r record; r2 record; v_id uuid;
BEGIN
  SELECT * INTO r FROM public.reserve_ai_operation(
    'd2000000-0000-4000-8000-000000000001', 'ai-coach', 'd2a-key-000000000001', repeat('a',64));
  ASSERT r.status = 'reserved' AND r.gate = 'overage' AND r.reserved_tokens = 32768,
    'D2A overage reserve cap';
  v_id := r.reservation_id;
  ASSERT (SELECT tokens_remaining = 7232 AND tokens_reserved = 32768
            FROM public.ai_credits WHERE user_id = 'd2000000-0000-4000-8000-000000000001'),
    'D2A reserve moves available to reserved';

  SELECT * INTO r2 FROM public.reserve_ai_operation(
    'd2000000-0000-4000-8000-000000000001', 'ai-coach', 'd2a-key-000000000001', repeat('a',64));
  ASSERT r2.status = 'duplicate_reserved' AND r2.reservation_id = v_id, 'D2A duplicate key';
  SELECT * INTO r2 FROM public.reserve_ai_operation(
    'd2000000-0000-4000-8000-000000000001', 'ai-log-parse', 'd2a-key-000000000001', repeat('a',64));
  ASSERT r2.status = 'conflict', 'D2A key reused for another kind';
  SELECT * INTO r2 FROM public.reserve_ai_operation(
    'd2000000-0000-4000-8000-000000000001', 'ai-coach', 'd2a-key-000000000001', repeat('b',64));
  ASSERT r2.status = 'conflict' AND r2.reservation_id = v_id,
    'PR B key reused for another payload';
  ASSERT (SELECT anomaly FROM public.ai_credit_reservations WHERE id = v_id),
    'PR B payload conflict flagged anomaly';
  SELECT * INTO r2 FROM public.reserve_ai_operation(
    'd2000000-0000-4000-8000-000000000001', 'ai-coach', 'd2a-key-000000000099', 'not-a-fingerprint');
  ASSERT r2.status = 'denied', 'PR B malformed fingerprint denied';
  SELECT * INTO r2 FROM public.reserve_ai_operation(
    'd2000000-0000-4000-8000-000000000001', 'ai-coach', 'd2a-key-000000000002', repeat('a',64));
  ASSERT r2.status = 'denied', 'D2A second overage exceeds available balance';
  ASSERT (SELECT calls = 61 FROM public.ai_usage
           WHERE user_id = 'd2000000-0000-4000-8000-000000000001' AND kind = 'ai-coach'
             AND day = (now() AT TIME ZONE 'utc')::date),
    'D2A duplicate/denied burned quota';

  ASSERT public.settle_ai_operation(v_id, 'd2000000-0000-4000-8000-000000000002', 1000, NULL) = 'not_found',
    'D2A cross-user settle';
  ASSERT public.settle_ai_operation(v_id, 'd2000000-0000-4000-8000-000000000001', 1000, 'provider-1') = 'settled',
    'D2A settle';
  ASSERT public.settle_ai_operation(v_id, 'd2000000-0000-4000-8000-000000000001', 9999, NULL) = 'settled',
    'D2A duplicate settle idempotent';
  ASSERT (SELECT tokens_remaining = 39000 AND tokens_reserved = 0
            FROM public.ai_credits WHERE user_id = 'd2000000-0000-4000-8000-000000000001'),
    'D2A settle refunds unused reservation once';
  ASSERT (SELECT count(*) = 2 FROM public.ai_credit_ledger WHERE reservation_id = v_id),
    'D2A ledger reserve+settle only';

  -- Known failure releases hold and quota.
  SELECT * INTO r FROM public.reserve_ai_operation(
    'd2000000-0000-4000-8000-000000000002', 'ai-coach', 'd2a-key-000000000003', repeat('a',64));
  ASSERT r.status = 'reserved', 'D2A release setup';
  ASSERT public.release_ai_operation(r.reservation_id,
    'd2000000-0000-4000-8000-000000000002', 'known_failed', 'provider_rejected') = 'released',
    'D2A known-failed release';
  ASSERT public.release_ai_operation(r.reservation_id,
    'd2000000-0000-4000-8000-000000000002', 'known_failed', 'provider_rejected') = 'released',
    'D2A duplicate release idempotent';
  ASSERT (SELECT tokens_remaining = 40000 AND tokens_reserved = 0
            FROM public.ai_credits WHERE user_id = 'd2000000-0000-4000-8000-000000000002'),
    'D2A release refunds once';
  ASSERT (SELECT calls = 60 FROM public.ai_usage
           WHERE user_id = 'd2000000-0000-4000-8000-000000000002' AND kind = 'ai-coach'
             AND day = (now() AT TIME ZONE 'utc')::date),
    'D2A release restores quota';

  -- Uncertain keeps hold; later trusted usage can settle it.
  SELECT * INTO r FROM public.reserve_ai_operation(
    'd2000000-0000-4000-8000-000000000002', 'ai-coach', 'd2a-key-000000000004', repeat('a',64));
  ASSERT public.release_ai_operation(r.reservation_id,
    'd2000000-0000-4000-8000-000000000002', 'uncertain', 'timeout') = 'uncertain',
    'D2A uncertain transition';
  ASSERT (SELECT tokens_reserved = 32768 FROM public.ai_credits
           WHERE user_id = 'd2000000-0000-4000-8000-000000000002'),
    'D2A uncertain keeps hold';
  ASSERT (SELECT anomaly FROM public.ai_credit_reservations WHERE id = r.reservation_id),
    'D2A uncertain flagged anomaly';
  ASSERT public.settle_ai_operation(r.reservation_id,
    'd2000000-0000-4000-8000-000000000002', 40000, NULL) = 'settled',
    'D2A uncertain settle capped';
  ASSERT (SELECT anomaly AND charged_tokens = 32768 FROM public.ai_credit_reservations
           WHERE id = r.reservation_id), 'D2A over-cap anomaly recorded, charge capped';

  -- Expired reserved work reconciles to uncertain, never auto-refund.
  UPDATE public.ai_credits SET tokens_remaining = 40000, tokens_reserved = 0
   WHERE user_id = 'd2000000-0000-4000-8000-000000000002';
  SELECT * INTO r FROM public.reserve_ai_operation(
    'd2000000-0000-4000-8000-000000000002', 'ai-coach', 'd2a-key-000000000005', repeat('a',64));
  UPDATE public.ai_credit_reservations SET expires_at = now() - interval '1 minute'
   WHERE id = r.reservation_id;
  ASSERT public.reconcile_expired_ai_reservations(10) >= 1, 'D2A reconcile expired';
  ASSERT (SELECT status = 'uncertain' FROM public.ai_credit_reservations WHERE id = r.reservation_id),
    'D2A expired becomes uncertain';
  ASSERT (SELECT tokens_reserved = 32768 FROM public.ai_credits
           WHERE user_id = 'd2000000-0000-4000-8000-000000000002'),
    'D2A reconcile does not refund';

  -- Legacy NULL fingerprint cannot be guessed identical on replay.
  INSERT INTO public.ai_credit_reservations
    (user_id, idempotency_key, kind, gate, reserved_tokens, settled_tokens,
     charged_tokens, status, settled_at)
  VALUES ('d2000000-0000-4000-8000-000000000002', 'legacy-key-000000001',
          'ai-coach', 'ok', 0, 0, 0, 'settled', now());
  SELECT * INTO r2 FROM public.reserve_ai_operation(
    'd2000000-0000-4000-8000-000000000002', 'ai-coach', 'legacy-key-000000001', repeat('a',64));
  ASSERT r2.status = 'conflict', 'PR B legacy NULL fingerprint conflicts';
END $$;

-- Clients cannot call accounting or legacy debit RPCs.
DO $$ DECLARE f text; BEGIN
  FOREACH f IN ARRAY ARRAY[
    'public.reserve_ai_operation(uuid,text,text,text)',
    'public.settle_ai_operation(uuid,uuid,bigint,text)',
    'public.release_ai_operation(uuid,uuid,text,text)',
    'public.reconcile_expired_ai_reservations(integer)',
    'public.ai_gate(text)', 'public.claim_ai_call(text)',
    'public.spend_ai_tokens(text,bigint,boolean)'] LOOP
    ASSERT NOT has_function_privilege('anon', f, 'EXECUTE'), 'D2A anon can call ' || f;
    ASSERT NOT has_function_privilege('authenticated', f, 'EXECUTE'),
      'D2A authenticated can call ' || f;
    ASSERT has_function_privilege('service_role', f, 'EXECUTE'),
      'D2A service_role cannot call ' || f;
  END LOOP;
END $$;

ROLLBACK;
\echo 'AI CREDITS RESERVATION: xanh'
