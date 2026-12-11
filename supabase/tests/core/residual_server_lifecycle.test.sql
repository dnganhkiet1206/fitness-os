-- Residual server lifecycle: opportunistic expiry reconcile on reserve,
-- anomaly visibility, and fixed-window rate-limit buckets.
\set ON_ERROR_STOP 1
BEGIN;
INSERT INTO auth.users (id) VALUES
  ('d3000000-0000-4000-8000-000000000001'),
  ('d3000000-0000-4000-8000-000000000002')
ON CONFLICT DO NOTHING;

SET ROLE service_role;
INSERT INTO public.ai_credits (user_id, tokens_remaining, tokens_reserved) VALUES
  ('d3000000-0000-4000-8000-000000000001', 40000, 0)
ON CONFLICT (user_id) DO UPDATE SET tokens_remaining = EXCLUDED.tokens_remaining,
  tokens_reserved = 0;
INSERT INTO public.ai_usage (user_id, day, kind, calls) VALUES
  ('d3000000-0000-4000-8000-000000000001', (now() AT TIME ZONE 'utc')::date, 'ai-coach', 60)
ON CONFLICT (user_id, day, kind) DO UPDATE SET calls = EXCLUDED.calls, tokens = 0, overage_tokens = 0;
RESET ROLE;

DO $$
DECLARE r record; v_old uuid; i int; v_ok boolean;
BEGIN
  -- Expired reservation reconciles opportunistically on the next reserve:
  -- uncertain + anomaly + ledger, hold kept (never auto-refund).
  SELECT * INTO r FROM public.reserve_ai_operation(
    'd3000000-0000-4000-8000-000000000001', 'ai-coach', 'd3-key-0000000000001', repeat('a',64));
  ASSERT r.status = 'reserved' AND r.gate = 'overage', 'D3 reserve setup';
  v_old := r.reservation_id;
  UPDATE public.ai_credit_reservations SET expires_at = now() - interval '1 minute'
   WHERE id = v_old;
  -- Replay of the expired key reports duplicate_uncertain, not reserved.
  SELECT * INTO r FROM public.reserve_ai_operation(
    'd3000000-0000-4000-8000-000000000001', 'ai-coach', 'd3-key-0000000000001', repeat('a',64));
  ASSERT r.status = 'duplicate_uncertain' AND r.reservation_id = v_old,
    'D3 expired replay reconciled before duplicate check, got ' || r.status;
  ASSERT (SELECT status = 'uncertain' AND anomaly AND error_code = 'reservation_expired'
            FROM public.ai_credit_reservations WHERE id = v_old),
    'D3 expired becomes uncertain anomaly';
  ASSERT (SELECT tokens_reserved = 32768 FROM public.ai_credits
           WHERE user_id = 'd3000000-0000-4000-8000-000000000001'),
    'D3 reconcile keeps hold';
  ASSERT (SELECT count(*) = 1 FROM public.ai_credit_ledger
           WHERE reservation_id = v_old AND event_type = 'uncertain'
             AND error_code = 'reservation_expired'),
    'D3 reconcile ledger entry once';
  -- A second reserve does not double-ledger the same reservation.
  SELECT * INTO r FROM public.reserve_ai_operation(
    'd3000000-0000-4000-8000-000000000001', 'ai-coach', 'd3-key-0000000000001', repeat('a',64));
  ASSERT (SELECT count(*) = 1 FROM public.ai_credit_ledger
           WHERE reservation_id = v_old AND event_type = 'uncertain'),
    'D3 reconcile idempotent';

  -- Bounded: 25 expired rows, one reserve reconciles at most 20.
  INSERT INTO public.ai_credit_reservations
    (user_id, idempotency_key, kind, gate, reserved_tokens, status, expires_at)
  SELECT 'd3000000-0000-4000-8000-000000000002',
         'd3-bulk-' || lpad(g::text, 10, '0'), 'ai-log-parse', 'ok', 0,
         'reserved', now() - interval '1 hour' + (g || ' seconds')::interval
    FROM generate_series(1, 25) g;
  SELECT * INTO r FROM public.reserve_ai_operation(
    'd3000000-0000-4000-8000-000000000002', 'ai-log-parse', 'd3-key-0000000000002', repeat('a',64));
  ASSERT r.status = 'reserved', 'D3 bounded reconcile reserve succeeds';
  ASSERT (SELECT count(*) = 20 FROM public.ai_credit_reservations
           WHERE user_id = 'd3000000-0000-4000-8000-000000000002'
             AND status = 'uncertain' AND error_code = 'reservation_expired'),
    'D3 reconcile bounded at 20';
  ASSERT (SELECT count(*) = 5 FROM public.ai_credit_reservations
           WHERE user_id = 'd3000000-0000-4000-8000-000000000002'
             AND status = 'reserved' AND expires_at <= now()),
    'D3 remainder left for next reserve';

  -- Anomaly view surfaces the uncertain rows to operators.
  ASSERT EXISTS (SELECT 1 FROM public.ai_credit_anomalies WHERE id = v_old),
    'D3 anomaly view contains expired reservation';
  ASSERT NOT has_table_privilege('anon', 'public.ai_credit_anomalies', 'SELECT'),
    'D3 anon can read anomalies';
  ASSERT NOT has_table_privilege('authenticated', 'public.ai_credit_anomalies', 'SELECT'),
    'D3 authenticated can read anomalies';
  ASSERT has_table_privilege('service_role', 'public.ai_credit_anomalies', 'SELECT'),
    'D3 service_role cannot read anomalies';

  -- Rate limits: verify bucket is per-user, 30/hour.
  FOR i IN 1..30 LOOP
    ASSERT public.claim_edge_rate_limit('verify:d3000000-0000-4000-8000-000000000001'),
      'D3 verify attempt ' || i || ' within limit';
  END LOOP;
  ASSERT NOT public.claim_edge_rate_limit('verify:d3000000-0000-4000-8000-000000000001'),
    'D3 verify 31st attempt refused';
  ASSERT public.claim_edge_rate_limit('verify:d3000000-0000-4000-8000-000000000002'),
    'D3 verify bucket is per-user';

  -- Webhook coarse bucket: 120/minute.
  FOR i IN 1..120 LOOP
    v_ok := public.claim_edge_rate_limit('webhook:global');
    ASSERT v_ok, 'D3 webhook attempt ' || i || ' within limit';
  END LOOP;
  ASSERT NOT public.claim_edge_rate_limit('webhook:global'),
    'D3 webhook 121st attempt refused';

  -- Unknown bucket shapes fail closed and create nothing.
  ASSERT NOT public.claim_edge_rate_limit('verify:not-a-uuid'), 'D3 bad verify bucket';
  ASSERT NOT public.claim_edge_rate_limit('attacker:bucket'), 'D3 unknown bucket';
  ASSERT NOT EXISTS (SELECT 1 FROM public.edge_rate_limit_buckets
                      WHERE bucket IN ('verify:not-a-uuid', 'attacker:bucket')),
    'D3 unknown bucket created a row';

  -- Old windows for the same bucket are cleaned opportunistically.
  INSERT INTO public.edge_rate_limit_buckets (bucket, window_start, attempts)
  VALUES ('verify:d3000000-0000-4000-8000-000000000002', now() - interval '3 hours', 5);
  ASSERT public.claim_edge_rate_limit('verify:d3000000-0000-4000-8000-000000000002'),
    'D3 cleanup claim';
  ASSERT NOT EXISTS (SELECT 1 FROM public.edge_rate_limit_buckets
                      WHERE bucket = 'verify:d3000000-0000-4000-8000-000000000002'
                        AND window_start < date_trunc('hour', now()) - interval '2 hours'),
    'D3 old window not cleaned';

  -- Clients cannot claim buckets or touch the table directly.
  ASSERT NOT has_function_privilege('anon', 'public.claim_edge_rate_limit(text)', 'EXECUTE'),
    'D3 anon can claim rate limit';
  ASSERT NOT has_function_privilege('authenticated', 'public.claim_edge_rate_limit(text)', 'EXECUTE'),
    'D3 authenticated can claim rate limit';
  ASSERT has_function_privilege('service_role', 'public.claim_edge_rate_limit(text)', 'EXECUTE'),
    'D3 service_role cannot claim rate limit';
  ASSERT NOT has_table_privilege('anon', 'public.edge_rate_limit_buckets', 'SELECT'),
    'D3 anon can read rate limit buckets';
  ASSERT NOT has_table_privilege('authenticated', 'public.edge_rate_limit_buckets', 'UPDATE'),
    'D3 authenticated can write rate limit buckets';
END $$;

ROLLBACK;
\echo 'RESIDUAL SERVER LIFECYCLE: xanh'
