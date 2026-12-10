-- PR A provider-attempt evidence: lifecycle, idempotency, conflict anomaly,
-- cross-user denial, and unknown-cost semantics. Evidence writes must not
-- change credits or reservation state.
\set ON_ERROR_STOP 1
BEGIN;
\set A '''aa000000-0000-4000-8000-00000000000a'''
\set B '''ab000000-0000-4000-8000-00000000000b'''
\set R '''ac000000-0000-4000-8000-00000000000c'''
\set T1 '''ad000000-0000-4000-8000-00000000000d'''
\set T2 '''ae000000-0000-4000-8000-00000000000e'''
INSERT INTO auth.users (id) VALUES (:A), (:B);
INSERT INTO public.ai_credits (user_id, tokens_remaining, tokens_reserved)
VALUES (:A, 1000, 100);
INSERT INTO public.ai_credit_reservations
  (id, user_id, idempotency_key, kind, gate, reserved_tokens, status)
VALUES (:R, :A, 'provider-attempt-test-key', 'ai-coach', 'overage', 100, 'reserved');

SET ROLE service_role;
DO $$
DECLARE
  a uuid := 'aa000000-0000-4000-8000-00000000000a';
  b uuid := 'ab000000-0000-4000-8000-00000000000b';
  r uuid := 'ac000000-0000-4000-8000-00000000000c';
  t1 uuid := 'ad000000-0000-4000-8000-00000000000d';
  t2 uuid := 'ae000000-0000-4000-8000-00000000000e';
  s text;
BEGIN
  SELECT status INTO s FROM public.begin_ai_provider_attempt(t1, r, a, 1, 'provider_1', 'model-a');
  ASSERT s = 'created', 'PA1 begin not created: ' || s;
  SELECT status INTO s FROM public.begin_ai_provider_attempt(t1, r, a, 1, 'provider_1', 'model-a');
  ASSERT s = 'duplicate', 'PA2 begin replay not duplicate: ' || s;
  ASSERT (SELECT count(*) FROM public.ai_credit_provider_attempts WHERE reservation_id = r) = 1,
    'PA2 begin replay created a second attempt';
  SELECT status INTO s FROM public.begin_ai_provider_attempt(t1, r, a, 2, 'provider_2', 'model-b');
  ASSERT s = 'conflict', 'PA3 same attempt id with different identity not conflict: ' || s;
  SELECT status INTO s FROM public.begin_ai_provider_attempt(gen_random_uuid(), r, b, 1, 'provider_1', 'model-a');
  ASSERT s = 'denied', 'PA4 cross-user begin not denied: ' || s;

  ASSERT public.mark_ai_provider_attempt_dispatching(t1, b) = 'not_found',
    'PA5 cross-user dispatching was not denied';
  ASSERT public.mark_ai_provider_attempt_dispatching(t1, a) = 'dispatching',
    'PA6 dispatching transition failed';
  ASSERT public.mark_ai_provider_attempt_dispatching(t1, a) = 'duplicate',
    'PA7 dispatching replay not duplicate';

  ASSERT public.record_ai_provider_attempt_evidence(
    t1, a, 'accepted', 'req-1', 200) = 'recorded', 'PA8 accepted evidence failed';
  ASSERT public.record_ai_provider_attempt_evidence(
    t1, a, 'completed', 'req-1', 200, NULL, 10, 5, 15, 'reported') = 'recorded',
    'PA9 completed usage evidence failed';
  ASSERT public.record_ai_provider_attempt_evidence(
    t1, a, 'completed', 'req-1', 200, NULL, 10, 5, 15, 'reported') = 'recorded',
    'PA10 identical evidence replay failed';
  ASSERT public.record_ai_provider_attempt_evidence(
    t1, a, 'completed', 'req-1', 200, NULL, 10, 6, 16, 'reported') = 'conflict',
    'PA11 conflicting usage not conflict';
  ASSERT (SELECT total_tokens = 15 AND anomaly AND cost_state = 'unknown'
            AND provider_cost_minor IS NULL
          FROM public.ai_credit_provider_attempts WHERE id = t1),
    'PA12 conflict overwrote usage, missed anomaly, or forced unknown cost to zero';

  SELECT status INTO s FROM public.begin_ai_provider_attempt(t2, r, a, 2, 'provider_2', 'model-b');
  ASSERT s = 'created', 'PA13 second attempt not created';
  ASSERT (SELECT attempt_number FROM public.ai_credit_provider_attempts WHERE id = t2) = 2,
    'PA13 second attempt number is not 2';
  ASSERT public.mark_ai_provider_attempt_dispatching(t2, a) = 'dispatching',
    'PA14 second dispatching failed';
  ASSERT public.record_ai_provider_attempt_evidence(
    t2, a, 'unknown', 'req-2', 503, 'provider_uncertain') = 'recorded',
    'PA15 unknown evidence failed';
  ASSERT public.record_ai_provider_attempt_evidence(
    t2, a, 'reconciled', 'req-2', 503, NULL, NULL, NULL, NULL, 'unavailable',
    'non_billable_proven', NULL, NULL, 'provider-lookup:req-2') = 'recorded',
    'PA16 late reconciliation evidence failed';
  ASSERT public.record_ai_provider_attempt_evidence(
    t2, a, 'reconciled', NULL, NULL, NULL, NULL, NULL, NULL, 'unknown',
    'unknown', 0) = 'invalid',
    'PA17 unknown cost with zero amount was accepted';

  ASSERT (SELECT tokens_remaining = 1000 AND tokens_reserved = 100
          FROM public.ai_credits WHERE user_id = a),
    'PA18 evidence recording changed user credits';
  ASSERT (SELECT status = 'reserved' FROM public.ai_credit_reservations WHERE id = r),
    'PA19 evidence recording changed reservation state';
END $$;
RESET ROLE;

DO $$ BEGIN
  ASSERT NOT has_table_privilege('anon', 'public.ai_credit_provider_attempts', 'SELECT'),
    'PA20 anon can read provider attempts';
  ASSERT NOT has_table_privilege('authenticated', 'public.ai_credit_provider_attempts', 'SELECT'),
    'PA21 authenticated can read provider attempts';
  ASSERT NOT has_table_privilege('authenticated', 'public.ai_credit_provider_attempts', 'INSERT'),
    'PA22 authenticated can insert provider attempts';
END $$;

\echo 'PR A provider attempts: PA1–PA22 xanh'
ROLLBACK;
