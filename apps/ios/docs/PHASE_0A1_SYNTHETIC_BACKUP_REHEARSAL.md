# Phase 0A-1 — Synthetic Backup/Restore Rehearsal

Status: source-only tooling. No production data, credential, paid upgrade,
deploy, or production migration is involved.

## What this proves

`supabase/backup/synthetic_rehearsal.sh` creates two throwaway local
PostgreSQL 16 clusters and synthetic Storage-object bytes, then verifies the
mechanics end to end:

1. Logical dump (`pg_dump -Fc`) of a synthetic schema with foreign keys.
2. Storage archive for synthetic `progress-photos`, `exercise-media`, and
   `community-art` objects, with size/SHA-256 metadata rows in the database.
3. Manifest with per-file size and SHA-256.
4. Encryption of the bundle (AES-256-CBC, PBKDF2, ephemeral synthetic
   passphrase) plus a separate SHA-256 checksum of the encrypted artifact.
5. Corruption detection: a mutated copy must fail checksum verification.
6. Decrypt and restore into an isolated cluster; row counts, FK orphan scan,
   manifest hashes, and every Storage object hash are checked against the
   restored metadata.
7. Cleanup of both clusters and all temporary files; measured duration is
   printed in a redacted one-line report (counts only — no object names,
   credentials, signed URLs, or PII).

The script refuses to run when `DATABASE_URL`, `SUPABASE_DB_URL`, or `PGHOST`
is set, so it cannot be pointed at a real database by accident. It takes no
arguments and no credentials.

Run it with:

```sh
bash supabase/backup/synthetic_rehearsal.sh
```

CI runs the same script in the `backup-rehearsal` job of
`.github/workflows/sql-community.yml` whenever `supabase/**` changes.

## What this does not prove

- Supabase Auth identity restore, hosted RLS behavior, Storage API policies,
  or signed-URL owner/other-user access. Those need the isolated Supabase
  restore drill (Phase 0A-3) with separately approved data handling.
- That any production backup exists. Production capture (Phase 0A-2),
  encrypted off-site destination/retention, credential path, and recurring
  scheduling (Phase 0A-4) each need their own owner approval.
- Managed backup/PITR: on the current Free plan there is none; this rehearsal
  only validates the external logical-backup mechanics.

## Next gates (unchanged)

Phase 0C deployment/production migration stays gated on a real backup plus a
passed isolated restore drill. Do not treat a green synthetic rehearsal as
recovery proof for launch.
