# Repository map / Bản đồ repo

*29 Nov 2026. Which folders are live code, which are tooling, which are history. Update this
table when a folder changes role. — Thư mục nào là code đang chạy, thư mục nào là công cụ,
thư mục nào chỉ còn là lịch sử. Đổi vai trò một thư mục thì sửa bảng này.*

| Folder | Status | What it is (EN) | Là gì (VI) |
|---|---|---|---|
| `apps/ios/` | **Live — the product** | Native iOS app, watch app, widgets, local Swift packages. Start: `apps/ios/README.en.md` | App iOS native, app đồng hồ, widget, gói Swift. Bắt đầu: `apps/ios/README.md` |
| `supabase/migrations/` | **Live** | Database schema and RLS (118 migrations, applied in order; never edit an applied one) | Schema và RLS; không sửa migration đã áp |
| `supabase/schema/` | **Reference** | Read-only dump of the `public` schema as production has it (`reference.sql`), rebuilt locally from the applied migrations by `regenerate.sh`; never applied | Bản đọc schema hiện tại; không phải migration |
| `supabase/functions/` | **Live** | 12 Deno Edge Functions (AI, food scan, body check, purchases, account deletion) | Edge Function |
| `supabase/tests/` | **Live (CI)** | SQL test suites + mutation runners | Bộ test SQL + bộ phá thử |
| `apps/site/` | **Live** | Static support / legal / landing site required by the App Store (en/vi/es) | Trang hỗ trợ, pháp lý, landing tĩnh |
| `.github/workflows/` | **Live (CI)** | `ios.yml`, `quality-gate.yml`, `sql-community.yml`, `motion-kit.yml`, `ios-release-gate.yml`, `ios-a11y.yml`, `ios-analysis.yml`, `system-check.yml` | CI |
| `artifacts/exercise-visual-system/` | **Live (content)** | Motion Kit sources for 3D exercise guides; app copies are slimmed USDZ | Nguồn 3D bài tập (Motion Kit) |
| `docs/exercise-visual-system/` | **Live (docs)** | 3D pipeline architecture and per-exercise workflow | Tài liệu quy trình 3D |
| `docs/adr/`, `docs/adr/en/` | **Live (docs)** | Architecture decisions (Vietnamese originals, English translations) | Quyết định kiến trúc |
| `docs/audits/` | **Reference** | Security/backend audits (rounds 1–3, Master Audit 28 Nov) | Báo cáo kiểm toán |
| `docs/HISTORY.en.md`, `docs/BRANCH_ARCHIVE.md` | **Reference** | English history; where unmerged work from deleted branches lives | Lịch sử tiếng Anh; việc dở trên nhánh đã xoá |
| `spec/vectors/` | **Live (tests)** | Golden vectors read by `ASCNDTestSupport` and checked in `ios.yml` | Golden vector, test còn đọc |
| `spec/` (rest) | **History** | Contracts and QA matrices from the React Native era | Hợp đồng, ma trận QA thời RN |
| `native/` | **Legacy — keep** | Old React Native app. Not a behaviour reference ([ADR-0004](adr/en/0004-drop-rn-reference.md)), but `native/tools/check.mjs` is still a required CI gate — do not delete | App RN cũ; giữ vì bộ kiểm vẫn là cổng CI |
| `docs/MIGRATION_STATUS.md`, `docs/design/` | **History** | Porting status and design notes from Oct 2026 | Lịch sử port và thiết kế tháng 10 |
| `marketing/` | **Assets** | Promo videos and their sources; not built by CI | Video quảng cáo |
| `.agents/`, `.claude/`, `.impeccable/` | **Tooling** | AI-assistant skills, settings and design-critique outputs; not part of the app | Công cụ cho trợ lý AI |
