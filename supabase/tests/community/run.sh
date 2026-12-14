#!/usr/bin/env bash
# Chạy THẬT migration cộng đồng trên một cụm Postgres tạm, rồi mọi bộ kịch bản
# phân quyền (chặn hai chiều, tự ẩn khi bị báo cáo, không tự gắn dấu xác
# minh, không bịa được số trên thẻ…). Cần Postgres 16 cục bộ; không đụng
# project Supabase nào.
#
#   bash supabase/tests/community/run.sh
set -euo pipefail
HERE="$(cd "$(dirname "$0")" && pwd)"
ROOT="$(cd "$HERE/../../.." && pwd)"
BIN="${PG_BIN:-/usr/lib/postgresql/16/bin}"
DIR="$(mktemp -d /var/tmp/ascnd-pg-XXXX)"
PORT="${PG_PORT:-55439}"
RUNAS=()
if [ "$(id -u)" = 0 ]; then id postgres >/dev/null 2>&1 || useradd -m postgres; chown postgres "$DIR"; RUNAS=(su postgres -c); fi
run() { if [ ${#RUNAS[@]} -gt 0 ]; then "${RUNAS[@]}" "$*"; else bash -c "$*"; fi; }
run "$BIN/initdb -D $DIR/data -A trust -U postgres >/dev/null"
run "$BIN/pg_ctl -D $DIR/data -o '-p $PORT -k $DIR' -l $DIR/log start >/dev/null"
trap 'run "$BIN/pg_ctl -D $DIR/data stop -m fast >/dev/null"; rm -rf "$DIR"' EXIT
sleep 1
P=(psql -h "$DIR" -p "$PORT" -U postgres -q -v ON_ERROR_STOP=1)
# Tệp ca chung của tìm kiếm (#130): community_search_shared.test.sql đọc nó.
export SEARCH_CASES="$HERE/search_cases.json"
# Mọi `SET ROLE anon` phải đi ngay sau `pg_temp.anon()` trên cùng dòng (#21):
# sub do `pg_temp.who()` đặt sống sót qua RESET ROLE, và một kịch bản "anon
# không làm được X" viết thiếu helper chạy với danh tính của người dùng cuối
# cùng — sáu kịch bản rỗng nghĩa hoặc đỏ nhờ may ở #14 đều từ chỗ này.
bad="$(grep -nH 'SET ROLE anon' "$HERE"/*.test.sql | grep -vE '^[^:]+:[0-9]+:[[:space:]]*--' | grep -v 'pg_temp.anon(); SET ROLE anon' || true)"
if [ -n "$bad" ]; then echo "SET ROLE anon thiếu pg_temp.anon() đứng trước:"; echo "$bad"; exit 1; fi
# #150: `display_name_folded` là cột SINH từ community_fold. `CREATE OR REPLACE`
# hàm ấy về sau KHÔNG tính lại các giá trị đã lưu — một migration như thế phải
# tự tính lại cột (và nhắc tên nó). Đỏ ở đây, trước khi có dữ liệu nào để lệch.
# Chỉ bắt CREATE [OR REPLACE] FUNCTION: `ALTER FUNCTION … SET search_path` không
# đổi thân hàm (thân chỉ gọi lower/translate/coalesce của pg_catalog), nên không
# có giá trị đã lưu nào lệch (12/12, migration 20261212200000).
seen=0
for m in "$ROOT"/supabase/migrations/*.sql; do
  case "$m" in *_community_search_unaccent_folded_column.sql) seen=1; continue;; esac
  if [ $seen = 1 ] && grep -qiE "CREATE([[:space:]]+OR[[:space:]]+REPLACE)?[[:space:]]+FUNCTION[[:space:]]+public\.community_fold" "$m" && ! grep -q "display_name_folded" "$m"; then
    echo "$(basename "$m") định nghĩa lại community_fold mà không tính lại community_profiles.display_name_folded (#150)"; exit 1
  fi
done
"${P[@]}" -f "$HERE/supabase-stub.sql"
# MỌI migration cộng đồng, theo thứ tự tên tệp — migration Progress/Recipe của
# giai đoạn 2 tự được áp ở đây mà không ai phải sửa script này.
for m in "$ROOT"/supabase/migrations/*_community_*.sql; do "${P[@]}" -f "$m"; done
# MỌI bộ kịch bản, theo thứ tự tên tệp (foundation trước) — bộ của Progress và
# Recipe tự chạy ở đây mà không ai phải sửa script này.
for t in "$HERE"/*.test.sql; do (cd /var/tmp && "${P[@]}" -f "$t"); done

# Seed tài khoản chính thức: chạy HAI lần, phải ra đúng 3 bài, dấu xác minh
# bật, và mọi bài tập trỏ vào thư viện chung.
OFF=0ff1c1a1-0000-0000-0000-00000000a5cd
"${P[@]}" -c "INSERT INTO auth.users VALUES ('$OFF'); INSERT INTO public.exercises (user_id, name) SELECT NULL, n FROM unnest(ARRAY['Bench Press','Overhead Press','Dumbbell Curl','Pull-up','Barbell Row','Lat Pulldown','Barbell Squat','Romanian Deadlift','Leg Press']) n;"
(cd /var/tmp && "${P[@]}" -v official=$OFF -f "$ROOT/supabase/seed/community-official.sql" && "${P[@]}" -v official=$OFF -f "$ROOT/supabase/seed/community-official.sql")
"${P[@]}" -c "DO \$\$ BEGIN
  ASSERT (SELECT count(*) FROM community_posts WHERE author_id = '$OFF') = 3, 'seed: phải đúng 3 bài sau hai lần chạy';
  ASSERT (SELECT is_official FROM community_profiles WHERE user_id = '$OFF'), 'seed: chưa có dấu xác minh';
  ASSERT NOT EXISTS (SELECT 1 FROM community_posts p, jsonb_array_elements(p.payload->'exercises') e WHERE p.author_id = '$OFF' AND (e->>'library')::boolean IS NOT TRUE), 'seed: có bài tập không thuộc thư viện';
  ASSERT (SELECT count(*) FROM community_challenges WHERE title = '30 ngày kỷ luật') = 1, 'seed: phải đúng 1 thử thách sau hai lần chạy';
  ASSERT (SELECT title_en FROM community_challenges WHERE title = '30 ngày kỷ luật') = '30 Days of Consistency', 'seed: thử thách mở màn thiếu bản tiếng Anh (#172)';
END \$\$;"
echo "SEED TÀI KHOẢN CHÍNH THỨC ĐÚNG"
