# Kế hoạch deploy Supabase — đợt 12/2026

Lập 11/12/2026 theo yêu cầu của Kiệt ("Lập kế hoạch deploy"). Đây là **kế hoạch**, chưa chạy gì.
Mỗi bước chạm production cần Kiệt duyệt trong chat, từng bước một (AGENTS.md). Cách làm chung
(khoá bí mật, thứ tự, quay lại) theo [`ENV_DEPLOY_RUNBOOK.md`](ENV_DEPLOY_RUNBOOK.md); tệp này là
phần cụ thể cho đợt này.

## Hiện trạng (đo 11/12, chỉ đọc)

| | Production | Repo |
|---|---|---|
| Migration | 107 đã áp | 118 — **11 chờ** |
| Edge Function | 9 đang chạy, bản 28/10 – 28/11 | 12 — cả 9 đã cũ 19–35 commit; `verify-purchase`, `store-webhook`, `admin-art` chưa có trên server |
| Khoá bí mật | 5 khoá AI + khoá nền tảng | Chưa có nhóm billing Apple (8 khoá), chưa có nhóm thu hồi Sign in with Apple (4 khoá) |

**Ràng buộc chính:** mọi function trong repo gọi `reserve_ai_operation` và `claim_edge_rate_limit`,
hai RPC chỉ có trong migration đang chờ. Vì vậy **không deploy riêng function nào được** trước khi
áp nhóm migration credits — function mới sẽ lỗi. Ngược lại, áp migration credits mà giữ function
cũ thì AI cũng hỏng (migration thu hồi `ai_gate` / `claim_ai_call` / `spend_ai_tokens` mà bản cũ
đang gọi). Hai thứ phải đi liền nhau.

Đã kiểm trên Postgres tạm ở máy (không đụng production): nhóm credits áp được **độc lập** với nhóm
billing; áp credits trước rồi billing sau cho cùng kết quả như áp theo thứ tự ngày (hai nhóm không
định nghĩa chung hàm / bảng / policy nào).

## Đợt 1 — AI credits + cập nhật mọi function AI (làm được ngay khi Kiệt duyệt)

**Migration (4):** `20261210000000_phase_d2a_credits_reservation`,
`20261210030000_residual_server_lifecycle`, `20261210110000_pr_a_provider_attempt_evidence`,
`20261210210000_pr_b_logical_idempotency`.

**Function (9, cùng một commit):** `ai-coach`, `ai-coach-memory`, `ai-log-parse`, `ai-meal-suggest`,
`ai-smart-nudges`, `ai-weekly-review`, `body-check`, `scan-food`, `delete-account`.
`admin-art` (công cụ quản trị ảnh) tuỳ Kiệt — không người dùng nào gọi.

**Thay đổi người dùng thấy — Kiệt phải quyết trước:** RPC mới tính hạn mức theo gói
(`current_tier()`), mà chưa ai mua được gói nên **mọi tài khoản là Free**:

| | Hiện nay trên production | Sau đợt 1 (Free) |
|---|---|---|
| Chụp món + đo mỡ AI | 40 + 20 lượt / ngày | **3 lượt / tuần** (gộp cả hai) |
| Tổng kết tuần AI | 10 / ngày | **khoá** |
| Coach / gợi ý bữa / nhắc thông minh | 60 / 30 / 30 mỗi ngày | không đổi (quá mức thì trừ credit, không có credit thì từ chối) |

**Kiệt chọn 11/12: "Chấp nhận giới hạn"** (lựa chọn 1). Vẫn cần duyệt riêng lệnh áp migration và deploy function.

Đây là mô hình gói "giả định" ghi trong sổ hạn chế, chưa phải quyết định giá. Ba lựa chọn:

1. **Chấp nhận** — app chưa phát hành, mọi tài khoản là test; Kiệt tự thấy giới hạn Free thật.
2. **Hoãn giới hạn** — thêm một migration nhỏ để Free tạm giữ mức hiện nay cho tới khi mở bán
   (cần viết + kiểm thêm, rồi bỏ đi trước khi phát hành).
3. **Chờ** — chưa làm đợt 1; các bản sửa AI từ 28/10 vẫn chưa tới người dùng.

**Các bước (mỗi bước chờ Kiệt duyệt):**

1. Chuẩn bị (không đụng production): PR có function mới nhất đã gộp vào `native/ios-rewrite`, CI
   xanh trên đúng commit; ghi SHA. Gói Free của Supabase **không có sao lưu tự động / PITR** —
   Kiệt chấp nhận rủi ro (dữ liệu là test), hoặc xuất dữ liệu trước bằng `supabase db dump`
   (cần Docker chạy).
2. Chạy thử: thư mục tạm chỉ gồm migration đã áp + 4 tệp trên, `supabase db push --linked
   --include-all --dry-run` → phải liệt kê đúng 4 tệp.
3. Áp 4 migration, **ngay sau đó** `supabase functions deploy <9 tên>` từ cùng commit (khoảng
   một phút AI có thể lỗi giữa hai lệnh).
4. Kiểm (chỉ đọc): `supabase migration list --linked`; `supabase functions list` (phiên bản mới,
   cùng giờ); gọi `POST {}` không token vào từng function → `401`; trên iPhone: Coach trả lời,
   chụp món, đo mỡ, gợi ý bữa, tổng kết tuần (Free: phải báo khoá, không lỗi lạ); xem log function
   trên dashboard.
5. Sinh lại `supabase/schema/reference.sql`, ghi sổ hạn chế + báo #527.

**Quay lại nếu hỏng:** không có migration đảo ngược, và function cũ không chạy được trên schema mới
(RPC cũ đã thu hồi). Cách duy nhất là **sửa tiến** (migration / function mới). Đó là lý do bước 2 và
bước kiểm trên Postgres tạm phải xanh trước.

### Kết quả đợt 1 — ĐÃ DEPLOY 12/12/2026 (Kiệt duyệt trong chat: "Deploy đợt 1")

- Nguồn: merge commit `6f015382` (PR #1116 + #1117), CI xanh trên đúng commit ấy.
- 18:51:17–18:51:21 UTC: áp `20261210000000`, `20261210030000`, `20261210110000`,
  `20261210210000` (`supabase db push --linked --include-all` từ thư mục tạm chỉ gồm migration đã áp
  + 4 tệp này; dry-run trước: đúng 4 tệp).
- 18:51:30 UTC: deploy 9 function (`--use-api`): ai-coach v31, ai-coach-memory v12, ai-log-parse v6,
  ai-meal-suggest v12, ai-smart-nudges v15, ai-weekly-review v14, body-check v2, scan-food v11,
  delete-account v3. Khoảng hở giữa migration và function ≈ 9 giây.
- Kiểm (chỉ đọc): `migration list` khớp 4 dòng; `POST {}` không token → 401 ở cả 9 function; log
  function sau deploy: khởi động bình thường, 0 lỗi; `reserve_ai_operation` / `claim_edge_rate_limit`
  chỉ service_role gọi được; `ai_gate` / `claim_ai_call` / `spend_ai_tokens` đã thu hồi khỏi
  `authenticated`. `supabase/schema/reference.sql` sinh lại: 111 migration, 72 bảng, 115 hàm, 131 policy.
- **NOT RUN:** gọi AI thật bằng tài khoản đăng nhập (Coach, chụp món, đo mỡ, gợi ý bữa, tổng kết tuần
  bị khoá với Free) — cần Kiệt thử trên iPhone; `admin-art` chưa deploy (không ai gọi).

### `body-check` v8 — ĐÃ DEPLOY 23/12/2026 (Kiệt duyệt trong chat: "Đưa lên")

- Nguồn: merge commit `fb8e35dc` (PR #1210 + #1211). Chỉ một function, không migration.
- 20:26:22 UTC: `supabase functions deploy body-check --use-api`, v7 → v8. Đổi: luật chấm ảnh (`rejection`), và
  `guard.ts` từ chối ngày không có thật (30/02).
- Kiểm: `OPTIONS` 200, `POST {}` không token 401, `GET` 405; tải mã trên server về so, 6 tệp trùng repo; log khởi động
  bình thường, 0 lỗi; test của function 32/32.
- **NOT RUN:** gọi AI thật bằng tài khoản đăng nhập (ảnh thật, tranh vẽ, ảnh mặc áo khoác).

## Đợt 2 — Billing Apple + giới hạn gói (CHỜ — chưa đủ điều kiện)

**Migration (7):** `20261208184500`, `20261208221500`, `20261208230000`, `20261209010500`
(chuỗi sở hữu / thứ tự / chống trùng giao dịch Apple), `20261210010000`, `20261210020000`
(entitlement nhiều chuỗi, toàn vẹn billing), `20261209200000` (server ép giới hạn gói).

**Function:** `verify-purchase`, `store-webhook` (lần đầu lên server).

**Điều kiện (sổ hạn chế §1, chặn bởi đầu tư):** product Plus / Max trong App Store Connect; quyết
định giá và quyền lợi từng gói; 8 khoá `PRODUCT_ID_PLUS`, `PRODUCT_ID_MAX`, `APPLE_ENV`,
`APPLE_BUNDLE_ID`, `APPLE_APP_ID`, `APPLE_KEY_ID`, `APPLE_ISSUER_ID`, `APPLE_PRIVATE_KEY`; điền
product ID vào cấu hình app **sau cùng**. Sau deploy: thử đủ vòng mua / khôi phục / gia hạn / hết
hạn / hoàn tiền trên Sandbox trước khi nói "bán được".

## Việc kèm, không chặn đợt nào

- **Thu hồi Sign in with Apple khi xoá tài khoản** (App Store 5.1.1(v)): cần 4 khoá
  `APPLE_SIGNIN_*`; thiếu thì `delete-account` bỏ qua và ghi log. Cần trước khi nộp App Store.
- ~~Gỡ `session_rpe_source`, `duration_sec` khỏi `SupabaseRemoteWriter.undeployedColumns` (hai cột
  đã lên).~~ **Xong 14/12:** đọc lại `information_schema` trên production thấy đủ hai cột; danh sách
  để rỗng, cơ chế gửi lại giữ cho migration sau.
- ~~`community_fold` chưa ghim `search_path` (cảnh báo nhẹ) — gộp vào migration kế tiếp.~~ **Xong
  12/12** trong `20261212200000_revoke_trigger_function_execute` (PR #1120).
- ~~Xoá 7 bảng không còn dùng — Kiệt duyệt riêng.~~ **14/12, không làm:** đếm lại chỉ có 4 bảng
  (`habit_nudges`, `scan_history`, `wearable_sources`, `weekly_reviews`), cả 4 đều 0 hàng, không
  view / khoá ngoại / hàm SQL / dòng Swift hay Edge Function nào chạm. Repo đã chốt giữ trong
  `native/tools/dead-schema.mjs` (xoá bảng không đảo được, bảng rỗng không tốn gì, truy vấn đã gỡ).
  Dời đi phải sửa `types.ts`, `dead-schema.mjs`, `owner_rls.test.sql`, `reference.sql` và chạy một
  migration production mà gần như không được gì.
