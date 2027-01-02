# Draft migrations / Migration nháp

SQL here has **not** been applied and is not picked up by `supabase db push`. `supabase/tests/all-migrations/run.sh`
(CI job `all-migrations`) applies every draft to a throwaway Postgres, so a draft keeps working while the schema moves on.

Mỗi bản nháp có ba tệp: `<tên>.before.sql` (dữ liệu mẫu), `<tên>.sql`, `<tên>.after.sql` (kiểm sau khi áp).

## `20270102140000_xsuite_remove_social.sql`: gỡ Cộng đồng khỏi máy chủ

**Xoá vĩnh viễn** 21 bảng `community_*` / `dm_*`, 75 hàm và trigger Cộng đồng trên `workout_sessions`.
**Giữ** vai trò, nhật ký quản trị (cả dòng cũ), góp ý, công cụ AI, ví Gains / xu, mẫu buổi tập.

Chỉ chạy khi Kiệt duyệt trong chat. Theo thứ tự:

1. Bản app đã gỡ Cộng đồng (PR 1268) được gộp và cài lên mọi máy đang dùng. Bản app cũ sẽ báo lỗi ở các màn Cộng đồng sau bước 4.
2. Đếm dòng của 21 bảng và cho Kiệt xem con số.
3. Sao lưu 21 bảng bằng `pg_dump`, mở tệp kiểm lại. Không có bước này thì không lấy lại được. Tệp có tin nhắn riêng: không đưa vào repo.
4. `supabase migration list`: nếu còn migration khác đang chờ (Apple billing…), `db push` sẽ chạy **cả chúng**, nên phải duyệt riêng hoặc chỉ áp đúng tệp này. Chuyển tệp vào `supabase/migrations/` với dấu thời gian lớn hơn mọi bản đã áp, sửa số migration trong tài liệu nối backend (`native/tools/backend-doc.mjs` chỉ chỗ), rồi áp.
5. Xoá edge function `admin-art` và bucket `community-art`. Bucket xoá qua Storage trong Dashboard, không bằng SQL.
6. Dọn repo: `supabase/functions/admin-art`, mục của nó trong `config.toml`, `supabase/seed/community-official.sql`, sinh lại `supabase/schema/reference.sql`. Bộ test `supabase/tests/community/` giữ lại: nó kiểm các migration cũ, vẫn nằm trong lịch sử.
