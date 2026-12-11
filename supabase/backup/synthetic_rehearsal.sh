#!/usr/bin/env bash
# Phase 0A-1 synthetic backup/restore rehearsal.
#
# Synthetic data only: this script creates two throwaway local PostgreSQL
# clusters and synthetic Storage-object bytes, then proves the mechanics
# dump -> manifest/hash -> encrypt -> checksum -> decrypt -> isolated
# restore -> row/FK/hash verification -> cleanup. It never connects to
# Supabase or any production system, takes no credentials, and refuses to
# run if a database URL is present in the environment so it cannot be
# pointed at a real database by accident.
#
# Usage: bash supabase/backup/synthetic_rehearsal.sh
set -euo pipefail

if [ -n "${DATABASE_URL:-}" ] || [ -n "${SUPABASE_DB_URL:-}" ] || [ -n "${PGHOST:-}" ]; then
  echo "REFUSED: database connection environment present; synthetic rehearsal only" >&2
  exit 2
fi

BIN="${PG_BIN:-/usr/lib/postgresql/16/bin}"
SRC_PORT="${ASCND_REHEARSAL_SRC_PORT:-55461}"
DST_PORT="${ASCND_REHEARSAL_DST_PORT:-55462}"
DIR="$(mktemp -d /var/tmp/ascnd-phase0a1-XXXX)"
chmod 700 "$DIR"
START_TS="$(date +%s)"

RUNAS=()
if [ "$(id -u)" = 0 ]; then
  id postgres >/dev/null 2>&1 || useradd -m postgres
  chown postgres "$DIR"
  RUNAS=(su postgres -c)
fi
run() { if [ ${#RUNAS[@]} -gt 0 ]; then "${RUNAS[@]}" "$*"; else bash -c "$*"; fi; }

cleanup() {
  run "$BIN/pg_ctl -D $DIR/src stop -m fast >/dev/null 2>&1" || true
  run "$BIN/pg_ctl -D $DIR/dst stop -m fast >/dev/null 2>&1" || true
  rm -rf "$DIR"
}
trap cleanup EXIT

fail() { echo "ALERT phase0a1_rehearsal_failed reason=$1" >&2; exit 1; }

# --- synthetic source cluster -------------------------------------------------
run "$BIN/initdb -D $DIR/src -A trust -U postgres >/dev/null"
run "$BIN/pg_ctl -D $DIR/src -o '-p $SRC_PORT -k $DIR' -l $DIR/src.log -w start >/dev/null"
SRC=(psql -h "$DIR" -p "$SRC_PORT" -U postgres -q -v ON_ERROR_STOP=1)
"${SRC[@]}" >/dev/null <<'SQL'
create table synthetic_users (id uuid primary key, label text not null);
create table synthetic_workouts (
  id bigint primary key,
  user_id uuid not null references synthetic_users(id),
  volume_kg numeric not null
);
create table synthetic_storage_objects (
  bucket text not null,
  path text not null,
  size_bytes bigint not null,
  sha256 text not null,
  primary key (bucket, path)
);
insert into synthetic_users values
  ('11111111-1111-1111-1111-111111111111', 'synthetic-user-a'),
  ('22222222-2222-2222-2222-222222222222', 'synthetic-user-b');
insert into synthetic_workouts values
  (1, '11111111-1111-1111-1111-111111111111', 1000),
  (2, '11111111-1111-1111-1111-111111111111', 1250),
  (3, '22222222-2222-2222-2222-222222222222', 900);
SQL

# Synthetic Storage bytes (private + public buckets) and matching metadata.
mkdir -p "$DIR/storage/progress-photos" "$DIR/storage/exercise-media" "$DIR/storage/community-art"
printf 'synthetic-private-photo-bytes-a' > "$DIR/storage/progress-photos/a.bin"
printf 'synthetic-private-photo-bytes-b' > "$DIR/storage/progress-photos/b.bin"
printf 'synthetic-public-exercise-bytes' > "$DIR/storage/exercise-media/c.bin"
printf 'synthetic-public-art-bytes' > "$DIR/storage/community-art/d.bin"
python3 - "$DIR" <<'PY' > "$DIR/storage_metadata.sql"
import hashlib, os, sys
root = os.path.join(sys.argv[1], "storage")
for bucket in sorted(os.listdir(root)):
    for name in sorted(os.listdir(os.path.join(root, bucket))):
        data = open(os.path.join(root, bucket, name), "rb").read()
        digest = hashlib.sha256(data).hexdigest()
        print(
            "insert into synthetic_storage_objects values "
            f"('{bucket}', '{name}', {len(data)}, '{digest}');"
        )
PY
"${SRC[@]}" -f "$DIR/storage_metadata.sql" >/dev/null

# --- capture: dump + storage archive + manifest, then encrypt -----------------
mkdir -p "$DIR/bundle"
pg_dump -h "$DIR" -p "$SRC_PORT" -U postgres -Fc -f "$DIR/bundle/db.dump" postgres
tar -cf "$DIR/bundle/storage.tar" -C "$DIR" storage
python3 - "$DIR/bundle" <<'PY'
import hashlib, json, os, sys
bundle = sys.argv[1]
files = {}
for name in sorted(os.listdir(bundle)):
    data = open(os.path.join(bundle, name), "rb").read()
    files[name] = {"size_bytes": len(data), "sha256": hashlib.sha256(data).hexdigest()}
manifest = {"format": "ascnd-phase0a1-synthetic-v1", "files": files}
with open(os.path.join(bundle, "manifest.json"), "w") as fh:
    json.dump(manifest, fh, indent=2, sort_keys=True)
PY
tar -cf "$DIR/backup.tar" -C "$DIR" bundle
# Ephemeral synthetic passphrase; never printed, deleted with the temp dir.
openssl rand -hex 32 > "$DIR/passphrase"
chmod 600 "$DIR/passphrase"
openssl enc -aes-256-cbc -pbkdf2 -salt -in "$DIR/backup.tar" \
  -out "$DIR/backup.tar.enc" -pass "file:$DIR/passphrase"
sha256sum "$DIR/backup.tar.enc" | awk '{print $1}' > "$DIR/backup.tar.enc.sha256"

# Failure-alert rehearsal: a corrupted copy must fail checksum verification.
cp "$DIR/backup.tar.enc" "$DIR/corrupt.enc"
printf 'x' >> "$DIR/corrupt.enc"
if [ "$(sha256sum "$DIR/corrupt.enc" | awk '{print $1}')" = "$(cat "$DIR/backup.tar.enc.sha256")" ]; then
  fail "corruption_not_detected"
fi
echo "corruption_detection=ok"

# --- restore into an isolated cluster -----------------------------------------
[ "$(sha256sum "$DIR/backup.tar.enc" | awk '{print $1}')" = "$(cat "$DIR/backup.tar.enc.sha256")" ] \
  || fail "checksum_mismatch"
mkdir -p "$DIR/restored"
openssl enc -d -aes-256-cbc -pbkdf2 -in "$DIR/backup.tar.enc" \
  -out "$DIR/restored/backup.tar" -pass "file:$DIR/passphrase"
tar -xf "$DIR/restored/backup.tar" -C "$DIR/restored"
python3 - "$DIR/restored/bundle" <<'PY' || fail "manifest_mismatch"
import hashlib, json, os, sys
bundle = sys.argv[1]
manifest = json.load(open(os.path.join(bundle, "manifest.json")))
assert manifest["format"] == "ascnd-phase0a1-synthetic-v1"
for name, meta in manifest["files"].items():
    data = open(os.path.join(bundle, name), "rb").read()
    assert len(data) == meta["size_bytes"], name
    assert hashlib.sha256(data).hexdigest() == meta["sha256"], name
PY
mkdir -p "$DIR/restored/storage-root"
tar -xf "$DIR/restored/bundle/storage.tar" -C "$DIR/restored/storage-root"

run "$BIN/initdb -D $DIR/dst -A trust -U postgres >/dev/null"
run "$BIN/pg_ctl -D $DIR/dst -o '-p $DST_PORT -k $DIR' -l $DIR/dst.log -w start >/dev/null"
pg_restore -h "$DIR" -p "$DST_PORT" -U postgres -d postgres \
  --no-owner --no-privileges "$DIR/restored/bundle/db.dump" >/dev/null
DST=(psql -h "$DIR" -p "$DST_PORT" -U postgres -q -v ON_ERROR_STOP=1 -At)

users="$("${DST[@]}" -c 'select count(*) from synthetic_users')"
workouts="$("${DST[@]}" -c 'select count(*) from synthetic_workouts')"
objects="$("${DST[@]}" -c 'select count(*) from synthetic_storage_objects')"
orphans="$("${DST[@]}" -c 'select count(*) from synthetic_workouts w left join synthetic_users u on u.id = w.user_id where u.id is null')"
[ "$users" = 2 ] && [ "$workouts" = 3 ] && [ "$objects" = 4 ] && [ "$orphans" = 0 ] \
  || fail "restored_counts users=$users workouts=$workouts objects=$objects orphans=$orphans"

# Every restored Storage object must match its restored DB metadata hash.
"${DST[@]}" -c "select bucket || '/' || path || ' ' || sha256 from synthetic_storage_objects order by 1" \
  > "$DIR/expected_hashes.txt"
while read -r rel digest; do
  actual="$(sha256sum "$DIR/restored/storage-root/storage/$rel" | awk '{print $1}')"
  [ "$actual" = "$digest" ] || fail "storage_hash_mismatch"
done < "$DIR/expected_hashes.txt"

DURATION="$(( $(date +%s) - START_TS ))"
echo "phase0a1_synthetic_rehearsal=pass users=$users workouts=$workouts storage_objects=$objects orphans=$orphans duration_s=$DURATION"
echo "scope=synthetic_only no_production_data no_supabase_auth_storage_api_proof"
