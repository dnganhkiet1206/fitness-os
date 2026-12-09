#!/usr/bin/env bash
# True two-session concurrency evidence for apply_apple_entitlement.
# Called by run.sh with ASCND_PG_SOCKET/ASCND_PG_PORT pointing at its temp PG16.
set -euo pipefail
SOCKET="${ASCND_PG_SOCKET:?missing ASCND_PG_SOCKET}"
PORT="${ASCND_PG_PORT:?missing ASCND_PG_PORT}"
PSQL=(psql -h "$SOCKET" -p "$PORT" -U postgres -q -v ON_ERROR_STOP=1 -At)
A='cccccccc-cccc-cccc-cccc-cccccccccccc'
B='dddddddd-dddd-dddd-dddd-dddddddddddd'
OUT="$(mktemp -d /var/tmp/ascnd-b3-concurrency-XXXX)"
trap 'rm -rf "$OUT"' EXIT

"${PSQL[@]}" <<SQL
INSERT INTO auth.users(id) VALUES ('$A'),('$B') ON CONFLICT DO NOTHING;
DELETE FROM public.apple_transaction_ownership WHERE original_transaction_id LIKE 'orig-concurrent-%';
DELETE FROM public.entitlements WHERE user_id IN ('$A','$B');
SQL

call() {
  local user="$1" original="$2" allow="$3" file="$4"
  "${PSQL[@]}" -c "SELECT pg_sleep(0.2); SELECT public.apply_apple_entitlement('$user','com.example.app','production','$original','max',now()+interval '30 days',$allow);" >"$file" 2>"$file.err"
}

# A and B claim the same chain simultaneously: exactly one applied.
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
SQL

# Same-owner duplicate verification simultaneously: both idempotently applied.
call "$A" orig-concurrent-same true "$OUT/s1" & p1=$!
call "$A" orig-concurrent-same true "$OUT/s2" & p2=$!
wait "$p1"; wait "$p2"
grep -qx applied "$OUT/s1"; grep -qx applied "$OUT/s2"

# Duplicate webhook updates (allow_claim=false) simultaneously after ownership.
call "$A" orig-concurrent-same false "$OUT/w1" & p1=$!
call "$A" orig-concurrent-same false "$OUT/w2" & p2=$!
wait "$p1"; wait "$p2"
grep -qx applied "$OUT/w1"; grep -qx applied "$OUT/w2"

"${PSQL[@]}" <<SQL
DO \$\$
BEGIN
  IF (SELECT count(*) FROM public.apple_transaction_ownership
      WHERE original_transaction_id='orig-concurrent-ab') <> 1 THEN
    RAISE EXCEPTION 'concurrent A/B created multiple owners';
  END IF;
  IF (SELECT count(*) FROM public.apple_transaction_ownership
      WHERE original_transaction_id='orig-concurrent-same') <> 1 THEN
    RAISE EXCEPTION 'same-owner duplicate created multiple owners';
  END IF;
END \$\$;
DELETE FROM public.apple_transaction_ownership WHERE original_transaction_id LIKE 'orig-concurrent-%';
DELETE FROM public.entitlements WHERE user_id IN ('$A','$B');
DELETE FROM auth.users WHERE id IN ('$A','$B');
SQL

echo 'apple ownership concurrency OK'
