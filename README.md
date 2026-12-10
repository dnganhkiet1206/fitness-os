# ASCND — fitness app / app fitness

**English** · [Tiếng Việt](#tiếng-việt)

ASCND is a native iOS training app with **Koa**, a koala companion. It tracks workouts,
nutrition, sleep, water and progress, with an AI layer (Insight, Koa Coach).

- **The product being built is the native iOS app** in `apps/ios` (SwiftUI, iOS 18+).
- Integration branch: `native/ios-rewrite`. Coordination and reports: GitHub issue #527.
- Backend: Supabase (`supabase/` — migrations, SQL tests, Edge Functions). AI uses
  ASCND's own provider config (`ASCND_AI_KEY` + `ASCND_AI_URL`, both required — there is
  no built-in fallback provider; optional `ASCND_AI_KEY_2`/`ASCND_AI_URL_2` and `_3`
  pairs are tried only on provider faults. See `supabase/functions/_shared/ai.ts` and
  the names-only manifest in `apps/ios/docs/ENV_DEPLOY_RUNBOOK.md`).

| Start here | |
|---|---|
| [`docs/HISTORY.en.md`](docs/HISTORY.en.md) | Product direction, codebase map, timeline, known gaps |
| [`docs/REPO_MAP.md`](docs/REPO_MAP.md) | Which folders are live, which are history |
| [`apps/ios/README.en.md`](apps/ios/README.en.md) | Build, run, test and the iOS architecture |
| [`CONTRIBUTING.md`](CONTRIBUTING.md) | Branches, PRs, CI, production changes, comment language |
| [`docs/adr/en/`](docs/adr/en/) | Architecture decisions (English) |

Quick checks:

```bash
(cd apps/ios/Packages/ASCNDKit && swift test)
(cd native && npm ci && node tools/check.mjs)   # legacy gate, still required by CI
(cd apps/ios && xcodegen generate)              # then open ASCND.xcodeproj
```

Most commit messages, PR descriptions and older docs are in Vietnamese; code identifiers
are in English. New core comments are bilingual or English (see `CONTRIBUTING.md`).

---

## Tiếng Việt

ASCND là app fitness của Kiệt, có Koa làm linh vật. App theo dõi buổi tập, dinh dưỡng, giấc ngủ, nước và tiến bộ, kèm một lớp AI (Insight, Koa Coach).

**Sản phẩm đang phát triển: app iOS native** ở `apps/ios` (SwiftUI). Nhánh tích hợp là `native/ios-rewrite`; điều phối và báo cáo ở issue #527.

| Thư mục | Là gì |
|---|---|
| `apps/ios/` | App iOS native (SwiftUI, xcodegen) — **nơi làm việc chính** |
| `supabase/` | Backend: migration, edge function (AI, …) |
| `native/` | App React Native cũ — chỉ còn giữ bộ kiểm `native/tools/check.mjs` (CI "Cổng chất lượng") và lịch sử ([ADR-0004](docs/adr/0004-drop-rn-reference.md)) |
| `spec/` | Vector test dùng chung (golden) |
| `marketing/` | Trang giới thiệu |
| `docs/` | ADR, quy trình chung |

Bảng đầy đủ thư mục nào còn dùng: [`docs/REPO_MAP.md`](docs/REPO_MAP.md).

App web Lovable cũ (React + Vite + Capacitor) đã gỡ khỏi nhánh này ngày 28/10/2026 — còn trong lịch sử git. AI dùng cấu hình nhà cung cấp của ASCND (`ASCND_AI_KEY` + `ASCND_AI_URL`, phải đặt cả hai — `supabase/functions/_shared/ai.ts`); không còn gateway/mặc định dự phòng nào trong mã: thiếu một biến thì bên AI ấy tắt. Bên dự phòng chỉ có khi tự cấu hình cặp `ASCND_AI_KEY_2`/`ASCND_AI_URL_2` (và `_3`), và chỉ được thử khi lỗi thuộc về nhà cung cấp. Danh mục tên biến (không giá trị) + thứ tự deploy/rollback: `apps/ios/docs/ENV_DEPLOY_RUNBOOK.md`.

## Bắt đầu ở đâu

Đọc `AGENTS.md` (mọi agent) hoặc `apps/ios/CLAUDE.md`, rồi theo thứ tự:
`apps/ios/docs/CONSTRAINTS_AND_DEFERRED.md` → `apps/ios/docs/PRODUCT_DECISION_V1.md` → `apps/ios/docs/EVIDENCE_BASED_PLANNING.md` (Today / DailyPlan / Koa direction, 04/12/2026) → `apps/ios/docs/AGENT_SESSION.md`.

## Kiểm nhanh

```bash
(cd apps/ios/Packages/ASCNDKit && swift test)
(cd native && npm ci && node tools/check.mjs)
(cd apps/ios && xcodegen generate)   # rồi build theo apps/ios/docs/AGENT_SESSION.md §6
```
