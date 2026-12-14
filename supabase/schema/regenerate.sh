#!/usr/bin/env bash
# Rebuilds supabase/schema/reference.sql: the `public` schema as production has it, for reading.
# It never connects to the production database. It applies, on a throwaway local Postgres 16,
# exactly the migrations that `supabase migration list --linked` reports as applied remotely
# (or every migration with --all), then dumps the schema. Not a migration; never apply it.
#
# Dựng lại reference.sql (schema `public` như production) để ĐỌC: áp đúng các migration đã lên
# production lên một Postgres tạm ở máy rồi xuất ra. Không kết nối DB production.
#
#   bash supabase/schema/regenerate.sh          # chỉ migration đã áp trên production
#   bash supabase/schema/regenerate.sh --all    # mọi migration trong repo (gồm cái chưa áp)
set -euo pipefail
export LC_ALL=C LANG=C  # Postgres trên macOS dừng nếu locale không hợp lệ
HERE="$(cd "$(dirname "$0")" && pwd)"
ROOT="$(cd "$HERE/../.." && pwd)"
BIN="${PG_BIN:-$(dirname "$(command -v pg_ctl)")}"
PORT="${PG_PORT:-55473}"
OUT="$HERE/reference.sql"

if [ "${1:-}" = "--all" ]; then
  applied=$(ls "$ROOT/supabase/migrations" | sed 's/_.*//')
  label="mọi migration trong repo (--all)"
else
  applied=$(cd "$ROOT" && supabase migration list --linked 2>/dev/null \
    | grep -o '"remote":"[0-9]\{14\}"' | grep -o '[0-9]\{14\}' || true)
  [ -n "$applied" ] || { echo "không đọc được danh sách migration production (cần supabase login + link); dùng --all nếu muốn" >&2; exit 1; }
  label="migration đã áp trên production"
fi

DIR="$(mktemp -d /var/tmp/ascnd-schema-XXXX)"
"$BIN/initdb" -D "$DIR/data" -A trust -U postgres --locale=C -E UTF8 >/dev/null
"$BIN/pg_ctl" -D "$DIR/data" -o "-p $PORT -k $DIR" -l "$DIR/log" -w start >/dev/null
trap '"$BIN/pg_ctl" -D "$DIR/data" stop -m fast >/dev/null; rm -rf "$DIR"' EXIT
export PGOPTIONS="-c client_min_messages=warning"
P=(psql -h "$DIR" -p "$PORT" -U postgres -q -v ON_ERROR_STOP=1)
"${P[@]}" -f "$ROOT/supabase/tests/all-migrations/stub.sql"
n=0
last=""
for m in "$ROOT"/supabase/migrations/*.sql; do
  v="$(basename "$m" | sed 's/_.*//')"
  grep -qx "$v" <<<"$applied" || continue
  "${P[@]}" -f "$m" >/dev/null
  n=$((n + 1)); last="$v"
done

{
  echo "-- ASCND — schema \`public\` tham chiếu (CHỈ ĐỂ ĐỌC, KHÔNG PHẢI MIGRATION, KHÔNG ÁP)."
  echo "-- Reference dump of the public schema. READ ONLY: not a migration, never apply it."
  echo "-- Dựng từ $n $label, mới nhất: $last."
  echo "-- Sinh lại: bash supabase/schema/regenerate.sh"
  echo
  pg_dump -h "$DIR" -p "$PORT" -U postgres --schema-only --schema=public --no-owner --no-privileges \
    --no-comments postgres \
    | grep -v '^-- Dumped \(from\|by\)' | grep -v '^\\\(un\)\?restrict ' | cat -s
} >"$OUT"
echo "ĐÃ GHI $OUT: $n migration, $(grep -c '^CREATE TABLE' "$OUT") bảng, $(grep -c '^CREATE FUNCTION\|^CREATE OR REPLACE FUNCTION' "$OUT") hàm, $(grep -c '^CREATE POLICY' "$OUT") policy"
