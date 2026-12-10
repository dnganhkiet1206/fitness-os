#!/usr/bin/env bash
# True multi-session concurrency evidence for apply_apple_entitlement (B3+B4).
# Called by run.sh with ASCND_PG_SOCKET/ASCND_PG_PORT pointing at its temp PG16.
# Each scenario launches separate psql processes (real DB sessions)
# synchronized by a common pg_sleep, then asserts final persisted state.
set -euo pipefail
SOCKET="${ASCND_PG_SOCKET:?missing ASCND_PG_SOCKET}"
PORT="${ASCND_PG_PORT:?missing ASCND_PG_PORT}"
PSQL=(psql -h "$SOCKET" -p "$PORT" -U postgres -q -v ON_ERROR_STOP=1 -At)
A='cccccccc-cccc-cccc-cccc-cccccccccccc'
B='dddddddd-dddd-dddd-dddd-dddddddddddd'
OUT="$(mktemp -d /var/tmp/ascnd-b4-concurrency-XXXX)"
trap 'rm -rf "$OUT"' EXIT

"${PSQL[@]}" <<SQL
INSERT INTO auth.users(id) VALUES ('$A'),('$B') ON CONFLICT DO NOTHING;
DELETE FROM public.apple_transaction_ownership WHERE original_transaction_id LIKE 'orig-concurrent-%';
DELETE FROM public.entitlements WHERE user_id IN ('$A','$B');
SQL

# call user original allow file [tier] [event_offset_seconds] [environment]
call() {
  local user="$1" original="$2" allow="$3" file="$4"
  local tier="${5:-max}" offset="${6:-0}" env="${7:-production}"
  local expires="TIMESTAMPTZ '2030-01-01+00'"
  if [ "$tier" = free ]; then expires="NULL"; fi
  "${PSQL[@]}" -c "SELECT pg_sleep(0.2); SELECT public.apply_apple_entitlement('$user','com.example.app','$env','$original','$tier',$expires,$allow,'tx-$original',TIMESTAMPTZ '2026-12-09 00:00:00+00'+make_interval(secs=>$offset));" >"$file" 2>"$file.err"
}

# Scenario B: A and B claim the same chain simultaneously: exactly one applied.
call "$A" orig-concurrent-ab true "$OUT/a" & pa=$!
call "$B" orig-concurrent-ab true "$OUT/b" & pb=$!
wait "$pa"; wait "$pb"
cat "$OUT/a" "$OUT/b" | grep -E '^(applied|ownership_conflict)$' | sort >"$OUT/ab-results"
printf 'applied\nownership_conflict\n' >"$OUT/ab-want"
diff -u "$OUT/ab-want" "$OUT/ab-results"
"${PSQL[@]}" <<SQL
DO \$\$
BEGIN
  IF (SELECT count(*) FROM public.entitlements
      WHERE user_id IN ('$A','$B') AND store_txn_id='orig-concurrent-ab' AND tier='max') <> 1 THEN
    RAISE EXCEPTION 'concurrent A/B did not grant exactly one account';
  END IF;
END \$\$;
DELETE FROM public.entitlements WHERE user_id IN ('$A','$B');
SQL

# Scenario A: same-owner duplicate verification simultaneously.
call "$A" orig-concurrent-same true "$OUT/s1" & p1=$!
call "$A" orig-concurrent-same true "$OUT/s2" & p2=$!
wait "$p1"; wait "$p2"
cat "$OUT/s1" "$OUT/s2" | grep -E '^(applied|duplicate)$' | sort >"$OUT/same-results"
printf 'applied\nduplicate\n' >"$OUT/same-want"
diff -u "$OUT/same-want" "$OUT/same-results"

# Duplicate webhook updates (allow_claim=false) simultaneously after ownership.
call "$A" orig-concurrent-same false "$OUT/w1" max 60 & p1=$!
call "$A" orig-concurrent-same false "$OUT/w2" max 60 & p2=$!
wait "$p1"; wait "$p2"
grep -qx duplicate "$OUT/w1"; grep -qx duplicate "$OUT/w2"

# Scenario C: webhook (allow_claim=false) races client verification (claim)
# on a fresh chain. Either order ends with one owner and one max grant.
call "$A" orig-concurrent-c true "$OUT/c-verify" & p1=$!
call "$A" orig-concurrent-c false "$OUT/c-webhook" & p2=$!
wait "$p1"; wait "$p2"
grep -qx applied "$OUT/c-verify"
grep -Eqx 'applied|duplicate|unknown_ownership' "$OUT/c-webhook"

# Scenario D: stale expiration (older event_at) races newer renewal.
"${PSQL[@]}" -c "SELECT public.apply_apple_entitlement('$A','com.example.app','production','orig-concurrent-d','max',now()+interval '30 days',true,'tx-d',TIMESTAMPTZ '2026-12-09 00:00:00+00');" >/dev/null
call "$A" orig-concurrent-d false "$OUT/d-renew" max 7200 & p1=$!
call "$A" orig-concurrent-d false "$OUT/d-stale" free 3600 & p2=$!
wait "$p1"; wait "$p2"
# Renewal may be duplicate (same tier, later expiry differs by seconds ->
# applied) ; stale must never win. Final state must stay max.
grep -Eqx 'applied|duplicate' "$OUT/d-renew"
grep -Eqx 'stale_event|applied' "$OUT/d-stale"
"${PSQL[@]}" <<SQL
DO \$\$
BEGIN
  IF NOT EXISTS (SELECT 1 FROM public.entitlements
                 WHERE user_id='$A' AND tier='max') THEN
    RAISE EXCEPTION 'stale expiration overwrote renewal';
  END IF;
END \$\$;
SQL

# Scenario E: Sandbox and Production for the same user/chain concurrently.
# Production must win; Sandbox must never leave a sandbox row behind.
"${PSQL[@]}" -c "DELETE FROM public.entitlements WHERE user_id='$A';" >/dev/null
call "$A" orig-concurrent-e true "$OUT/e-prod" max 0 production & p1=$!
call "$A" orig-concurrent-e true "$OUT/e-sbx" plus 0 sandbox & p2=$!
wait "$p1"; wait "$p2"
grep -qx applied "$OUT/e-prod"
grep -Eqx 'applied|sandbox_over_production_blocked' "$OUT/e-sbx"
"${PSQL[@]}" <<SQL
DO \$\$
BEGIN
  IF NOT EXISTS (SELECT 1 FROM public.entitlements
                 WHERE user_id='$A' AND store='apple' AND tier='max') THEN
    RAISE EXCEPTION 'sandbox/production race left wrong entitlement';
  END IF;
END \$\$;
SQL

# Scenario F: account deletion races transaction processing for B's chain.
"${PSQL[@]}" -c "SELECT public.apply_apple_entitlement('$B','com.example.app','production','orig-concurrent-f','max',now()+interval '30 days',true,'tx-f',TIMESTAMPTZ '2026-12-09 00:00:00+00');" >/dev/null
"${PSQL[@]}" -c "SELECT pg_sleep(0.2); DELETE FROM auth.users WHERE id='$B';" >"$OUT/f-del" 2>"$OUT/f-del.err" & p1=$!
call "$B" orig-concurrent-f false "$OUT/f-apply" max 60 & p2=$!
wait "$p1" || true
wait "$p2" || true
"${PSQL[@]}" <<SQL
DO \$\$
DECLARE result text;
BEGIN
  -- Ledger row survives with NULL owner and B's chain is not reclaimable.
  IF NOT EXISTS (SELECT 1 FROM public.apple_transaction_ownership
                 WHERE original_transaction_id='orig-concurrent-f' AND user_id IS NULL) THEN
    RAISE EXCEPTION 'deletion race released ownership lock';
  END IF;
  result := public.apply_apple_entitlement(
    '$A','com.example.app','production','orig-concurrent-f','max',
    now()+interval '30 days',true,'tx-f',TIMESTAMPTZ '2026-12-09 00:00:00+00'+interval '2 hours');
  IF result <> 'ownership_conflict' THEN
    RAISE EXCEPTION 'deleted owner chain reclaimable: %', result;
  END IF;
  IF (SELECT count(*) FROM public.apple_transaction_ownership
      WHERE original_transaction_id LIKE 'orig-concurrent-%'
        AND environment='production'
        AND original_transaction_id IN
          ('orig-concurrent-ab','orig-concurrent-same','orig-concurrent-c',
           'orig-concurrent-d','orig-concurrent-e','orig-concurrent-f')) <> 6 THEN
    RAISE EXCEPTION 'concurrency created duplicate ownership rows';
  END IF;
END \$\$;
DELETE FROM public.apple_transaction_ownership WHERE original_transaction_id LIKE 'orig-concurrent-%';
DELETE FROM public.entitlements WHERE user_id IN ('$A','$B');
DELETE FROM auth.users WHERE id IN ('$A','$B');
SQL

# Scenario G (D.2-B): cross-chain concurrent expire(Max) + renew(Plus) for
# one user in separate sessions; final tier must be Plus either order.
"${PSQL[@]}" <<SQL
INSERT INTO auth.users(id) VALUES ('$A') ON CONFLICT DO NOTHING;
DELETE FROM public.apple_transaction_ownership WHERE original_transaction_id LIKE 'orig-concurrent-g%';
DELETE FROM public.entitlements WHERE user_id='$A';
SELECT public.apply_apple_entitlement('$A','com.example.app','production','orig-concurrent-gmax','max',TIMESTAMPTZ '2030-01-01+00',true,'tx-gmax',TIMESTAMPTZ '2026-12-09 00:00:00+00');
SELECT public.apply_apple_entitlement('$A','com.example.app','production','orig-concurrent-gplus','plus',TIMESTAMPTZ '2030-02-01+00',true,'tx-gplus',TIMESTAMPTZ '2026-12-09 00:00:00+00');
SQL
call "$A" orig-concurrent-gmax false "$OUT/g-expire" free 3600 & p1=$!
call "$A" orig-concurrent-gplus false "$OUT/g-renew" plus 3600 & p2=$!
wait "$p1"; wait "$p2"
"${PSQL[@]}" <<SQL
DO \$\$
BEGIN
  PERFORM set_config('request.jwt.claim.sub','$A',true);
  IF public.current_tier() <> 'plus' THEN
    RAISE EXCEPTION 'D.2-B cross-chain concurrency final tier %', public.current_tier();
  END IF;
END \$\$;
DELETE FROM public.apple_transaction_ownership WHERE original_transaction_id LIKE 'orig-concurrent-g%';
DELETE FROM public.entitlements WHERE user_id='$A';
DELETE FROM auth.users WHERE id='$A';
SQL

echo 'apple ownership concurrency OK (scenarios A-G)'
