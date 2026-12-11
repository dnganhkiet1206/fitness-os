#!/usr/bin/env bash
# True multi-session concurrency for Phase D.2-A credits reservations.
set -euo pipefail
SOCKET="${ASCND_PG_SOCKET:?missing ASCND_PG_SOCKET}"
PORT="${ASCND_PG_PORT:?missing ASCND_PG_PORT}"
PSQL=(psql -h "$SOCKET" -p "$PORT" -U postgres -q -v ON_ERROR_STOP=1 -At)
A='d2c00000-0000-4000-8000-000000000001'
B='d2c00000-0000-4000-8000-000000000002'
OUT="$(mktemp -d /var/tmp/ascnd-d2a-concurrency-XXXX)"
trap 'rm -rf "$OUT"' EXIT

"${PSQL[@]}" <<SQL
INSERT INTO auth.users(id) VALUES ('$A'),('$B') ON CONFLICT DO NOTHING;
DELETE FROM public.ai_credit_reservations WHERE user_id IN ('$A','$B');
INSERT INTO public.ai_credits(user_id,tokens_remaining,tokens_reserved) VALUES
  ('$A',32768,0),('$B',32768,0)
ON CONFLICT (user_id) DO UPDATE SET tokens_remaining=EXCLUDED.tokens_remaining,tokens_reserved=0;
INSERT INTO public.ai_usage(user_id,day,kind,calls,tokens,overage_tokens) VALUES
  ('$A',(now() AT TIME ZONE 'utc')::date,'ai-coach',60,0,0),
  ('$B',(now() AT TIME ZONE 'utc')::date,'ai-coach',60,0,0)
ON CONFLICT (user_id,day,kind) DO UPDATE SET calls=60,tokens=0,overage_tokens=0;
SQL

# 50 independent sessions compete for exactly one coach reservation.
pids=()
for i in $(seq 1 50); do
  "${PSQL[@]}" -c "SET ROLE service_role; SELECT pg_sleep(0.2); SELECT status FROM public.reserve_ai_operation('$A','ai-coach','d2a-concurrent-$i-000000',repeat('a',64));" >"$OUT/a-$i" 2>"$OUT/a-$i.err" &
  pids+=($!)
done
for p in "${pids[@]}"; do wait "$p"; done
test "$(grep -h '^reserved$' "$OUT"/a-* | grep -v '\.err' | wc -l)" -eq 1
test "$(grep -h '^denied$' "$OUT"/a-* | grep -v '\.err' | wc -l)" -eq 49

# Same idempotency key concurrently: one reservation, one duplicate.
"${PSQL[@]}" -c "SET ROLE service_role; SELECT pg_sleep(0.2); SELECT status FROM public.reserve_ai_operation('$B','ai-coach','d2a-same-key-00000001',repeat('a',64));" >"$OUT/b-1" &
p1=$!
"${PSQL[@]}" -c "SET ROLE service_role; SELECT pg_sleep(0.2); SELECT status FROM public.reserve_ai_operation('$B','ai-coach','d2a-same-key-00000001',repeat('a',64));" >"$OUT/b-2" &
p2=$!
wait "$p1"; wait "$p2"
grep -hE '^(reserved|duplicate_reserved)$' "$OUT/b-1" "$OUT/b-2" | sort >"$OUT/b-results"
printf 'duplicate_reserved\nreserved\n' >"$OUT/b-want"
diff -u "$OUT/b-want" "$OUT/b-results"

# Same key, different payload concurrently: one reserved, one conflict.
"${PSQL[@]}" <<SQL
INSERT INTO auth.users(id) VALUES ('d2c00000-0000-4000-8000-000000000003') ON CONFLICT DO NOTHING;
DELETE FROM public.ai_credit_reservations WHERE user_id='d2c00000-0000-4000-8000-000000000003';
INSERT INTO public.ai_credits(user_id,tokens_remaining,tokens_reserved)
VALUES ('d2c00000-0000-4000-8000-000000000003',32768,0)
ON CONFLICT (user_id) DO UPDATE SET tokens_remaining=32768,tokens_reserved=0;
INSERT INTO public.ai_usage(user_id,day,kind,calls,tokens,overage_tokens)
VALUES ('d2c00000-0000-4000-8000-000000000003',(now() AT TIME ZONE 'utc')::date,'ai-coach',60,0,0)
ON CONFLICT (user_id,day,kind) DO UPDATE SET calls=60,tokens=0,overage_tokens=0;
SQL
C='d2c00000-0000-4000-8000-000000000003'
"${PSQL[@]}" -c "SET ROLE service_role; SELECT pg_sleep(0.2); SELECT status FROM public.reserve_ai_operation('$C','ai-coach','d2a-conflict-key-00001',repeat('a',64));" >"$OUT/c-1" &
p1=$!
"${PSQL[@]}" -c "SET ROLE service_role; SELECT pg_sleep(0.2); SELECT status FROM public.reserve_ai_operation('$C','ai-coach','d2a-conflict-key-00001',repeat('b',64));" >"$OUT/c-2" &
p2=$!
wait "$p1"; wait "$p2"
grep -hE '^(reserved|conflict)$' "$OUT/c-1" "$OUT/c-2" | sort >"$OUT/c-results"
printf 'conflict\nreserved\n' >"$OUT/c-want"
diff -u "$OUT/c-want" "$OUT/c-results"
test "$("${PSQL[@]}" -c "SELECT count(*) FROM public.ai_credit_reservations WHERE user_id='$C';")" = 1
test "$("${PSQL[@]}" -c "SELECT calls FROM public.ai_usage WHERE user_id='$C' AND kind='ai-coach' AND day=(now() AT TIME ZONE 'utc')::date;")" = 61

# Duplicate settlement concurrently charges once.
RID="$("${PSQL[@]}" -c "SELECT id FROM public.ai_credit_reservations WHERE user_id='$B' AND idempotency_key='d2a-same-key-00000001';")"
"${PSQL[@]}" -c "SET ROLE service_role; SELECT pg_sleep(0.2); SELECT public.settle_ai_operation('$RID','$B',1000,NULL);" >"$OUT/s-1" &
p1=$!
"${PSQL[@]}" -c "SET ROLE service_role; SELECT pg_sleep(0.2); SELECT public.settle_ai_operation('$RID','$B',1000,NULL);" >"$OUT/s-2" &
p2=$!
wait "$p1"; wait "$p2"
grep -qx settled "$OUT/s-1"; grep -qx settled "$OUT/s-2"

"${PSQL[@]}" <<SQL
DO \$\$
BEGIN
  IF (SELECT tokens_remaining <> 0 OR tokens_reserved <> 32768 FROM public.ai_credits WHERE user_id='$A') THEN
    RAISE EXCEPTION 'D2A concurrent reserve balance wrong';
  END IF;
  IF (SELECT count(*) FROM public.ai_credit_reservations WHERE user_id='$A') <> 1 THEN
    RAISE EXCEPTION 'D2A concurrent reserve created duplicates';
  END IF;
  IF (SELECT tokens_remaining <> 31768 OR tokens_reserved <> 0 FROM public.ai_credits WHERE user_id='$B') THEN
    RAISE EXCEPTION 'D2A concurrent settle charged more than once';
  END IF;
  IF (SELECT count(*) FROM public.ai_credit_ledger WHERE reservation_id='$RID' AND event_type='settled') <> 1 THEN
    RAISE EXCEPTION 'D2A concurrent settle ledger duplicate';
  END IF;
END \$\$;
DELETE FROM public.ai_credit_reservations WHERE user_id IN ('$A','$B','$C');
SQL
echo 'AI CREDITS CONCURRENCY: xanh'
