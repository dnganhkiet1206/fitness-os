# `supabase/schema/` — reference schema (read only)

`reference.sql` shows the `public` schema (tables, columns, constraints, functions, RLS policies,
indexes) as production has it, in one file. Use it to answer "what does this table look like now?"
without reading 100+ migrations. It is **not a migration**: the Supabase CLI never reads this
folder, and nobody should apply this file anywhere.

How it is built: `regenerate.sh` asks `supabase migration list --linked` which migrations
production has applied, applies exactly those on a throwaway local Postgres 16, and dumps the
schema. It never connects to the production database, so manual changes made in the Supabase
dashboard (outside migrations) would not show up here.

When to rebuild: after applying migrations to production, run `bash supabase/schema/regenerate.sh`
and commit the new `reference.sql` with the deploy record.

---

Bản đọc schema `public` như production đang có, gom trong một tệp, để khỏi dò hơn 100 migration.
Không phải migration, không áp. Sinh lại bằng `bash supabase/schema/regenerate.sh` sau mỗi lần áp
migration lên production (script chỉ dùng Postgres tạm ở máy, không kết nối DB production). Thay
đổi tay trên dashboard Supabase (ngoài migration) sẽ không hiện ở đây.
