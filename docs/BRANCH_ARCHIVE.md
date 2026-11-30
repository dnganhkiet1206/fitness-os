# Branch archive — 29/11/2026

**English.** On 29 Nov 2026 the repository was cleaned from 595 remote branches to 16
(the owner's request). Nothing was lost:

- **545 merged branches** — every commit is in the history of `native/ios-rewrite`
  (PRs are merged with merge commits, never squashed), so `git log native/ios-rewrite`
  shows them with their PR number and title.
- **Unmerged branches with a PR** — GitHub keeps every PR's commits forever at
  `refs/pull/<N>/head`; the PR page still shows the full diff and discussion.
- **Unmerged branches without a PR, or from November** — tagged `archive/<branch>` and
  pushed before deletion. Restore with `git switch -c <branch> archive/<branch>`.

The table lists the 34 deleted branches whose work was **not** merged.
Where the change history of the product lives: merge commits on `native/ios-rewrite`,
PR descriptions (found / changed / how checked / NOT RUN), `apps/ios/docs/CONSTRAINTS_AND_DEFERRED.md`
(dated ledger), issue #527 (progress reports), `docs/audits/`.

**Tiếng Việt.** Ngày 29/11/2026 dọn nhánh theo yêu cầu của chủ dự án: từ 595 còn 16, không
mất commit nào. Nhánh đã gộp nằm trong lịch sử `native/ios-rewrite`; nhánh chưa gộp có PR
còn trên trang PR; nhánh chưa gộp không có PR hoặc làm trong tháng 11 có tag `archive/<nhánh>`.
Muốn làm tiếp: `git switch -c <nhánh> archive/<nhánh>`. Bảng dưới là các nhánh đã xoá mà
việc **chưa** gộp.

| Date | Branch | Head | Kept at / Giữ ở | Last PR or commit |
|---|---|---|---|---|
| 2026-08-01 | `claude/ios-fitness-rebuild-fiyl9k` | `513319c679` | `archive/claude/ios-fitness-rebuild-fiyl9k` | #null null |
| 2026-08-25 | `worktree-lexical-noodling-finch` | `836f961b98` | PR #5 | #5 Add PRODUCT.md for ASCND (native/) |
| 2026-10-04 | `agent/c/today-skeleton` | `5f39aa0b32` | PR #284 | #284 [C] C-4 (#275): khung màn Today — 5 trạng thái baseline |
| 2026-10-05 | `agent/a/outbox-store` | `b437eeee88` | PR #250 | #250 [A] ASCNDStore: outbox trên SQLite (GRDB 7) — ghi xong mới báo "đã lưu" |
| 2026-10-05 | `agent/a/rest-lab` | `79dc0ce052` | PR #253 | #253 [A] Rest Lab (chỉ bản Debug): màn thử để Kiệt kiểm Live Activity trên iPhone |
| 2026-10-05 | `agent/a/sync-core` | `b91e22fece` | PR #242 | #242 [A] ASCNDCore/Sync: phân loại lỗi, lịch thử lại, hàng đợi Ghi nhận thuần |
| 2026-10-05 | `agent/c/append-vectors` | `25dcd21a6e` | PR #360 | #360 [C] #322: Append vectors |
| 2026-10-05 | `agent/c/async-states` | `d0ec931d9a` | PR #337 | #337 [C] C-12 (#301): DS async states |
| 2026-10-05 | `agent/c/c52-ios-ci-gate` | `9c4039202d` | PR #519 | #519 [C] C-52 (#518): thêm ios.yml vào native/ios-rewrite |
| 2026-10-05 | `agent/c/ds-pass2` | `1431cd9ac4` | PR #341 | #341 [C] C-15 (#304): DS second pass |
| 2026-10-05 | `agent/c/finish-flow` | `531d6cf502` | PR #354 | #354 [C] C-25 (#317): Finish flow |
| 2026-10-05 | `agent/c/pr-vectors` | `e0481114b5` | PR #358 | #358 [C] #321: PR golden vectors |
| 2026-10-05 | `agent/d/d28-contract-fix` | `25869c36f7` | PR #493 | #493 [D] D-28: align C-38 contract with A20/D-24 (#486) |
| 2026-10-05 | `agent/d/pr-backlog-classification` | `ad744552ab` | `archive/agent/d/pr-backlog-classification` | #null null |
| 2026-10-05 | `fix/d382-harness-skip` | `abd6647809` | PR #451 | #451 [C audit] Fix D-21 (#382): DifferentialHarness skip khi thiếu env vars |
| 2026-10-07 | `claude/b-l10n-probe` | `f7c5ed72d0` | `archive/claude/b-l10n-probe` | #null null |
| 2026-10-08 | `agent/c/parity-workout-fixes` | `5f7df4b1ea` | PR #526 | #526 [C] Parity a11y: VoiceOver label for bodyweight rows (#523) |
| 2026-10-08 | `claude/b-train-1` | `719e54eb94` | PR #539 | #539 [B] Integration train 1: #529 #471 #528 #533 #530 #531 #532 #534 #535 |
| 2026-10-12 | `claude/quirky-babbage-4toxjn` | `e3f8b2367e` | PR #531 | #531 [E] #527 1.3: onboarding vào bản Release — cổng sau đăng nhập + 11 màn trên Onboardin |
| 2026-10-21 | `claude/gd3-four-areas` | `6bcaf07dc6` | `archive/claude/gd3-four-areas` | #null null |
| 2026-10-21 | `claude/progress-status-mock` | `08cd00f53e` | `archive/claude/progress-status-mock` | #null null |
| 2026-10-23 | `landing/dark-premium-scroll-story` | `6ba55d688d` | PR #670 | #670 feat(landing): ASCND dark premium scroll story |
| 2026-10-24 | `claude/koa-room-wander` | `00c000b20b` | PR #687 | #687 feat(ios): Koa đi lại trong phòng bằng những cú nhảy |
| 2026-10-28 | `claude/main-cutover` | `9ba85f0cab` | PR #723 | #723 main → ASCND native iOS (thay app web Lovable cũ) |
| 2026-11-10 | `claude/koa-turn-clip` | `2b57b2859a` | `archive/claude/koa-turn-clip` | #864 fix(koa): mặt Koa khi quay nằm trong viền đầu (#527) |
| 2026-11-12 | `agent/c/backend-audits` | `00d045c777` | `archive/agent/c/backend-audits` | #null null |
| 2026-11-15 | `agent/c/bench-finalize` | `a51f0f8bca` | `archive/agent/c/bench-finalize` | #896 Bench press: chốt + lên product theo đối chiếu chuyển động thật (quyết định (a)) (#52 |
| 2026-11-15 | `agent/c/curl-finalize` | `57a42bce29` | `archive/agent/c/curl-finalize` | #895 Curl: chốt duyệt + lên product theo chuẩn đối chiếu chuyển động thật (#527) |
| 2026-11-16 | `claude/character-ref-proportions` | `0446c2b8ac` | `archive/claude/character-ref-proportions` | #null null |
| 2026-11-17 | `agent/c/koa-audit-2026-11-17` | `657478c736` | `archive/agent/c/koa-audit-2026-11-17` | #null null |
| 2026-11-17 | `claude/character-build-medium` | `57599f8a15` | `archive/claude/character-build-medium` | #null null |
| 2026-11-21 | `agent/c/koa-mascot-system` | `e96d7c2c25` | `archive/agent/c/koa-mascot-system` | #null null |
| 2026-11-28 | `agent/c/master-audit-2026-11-28` | `81bd08c851` | `archive/agent/c/master-audit-2026-11-28` | #null null |
| 2026-11-28 | `claude/3d-character-005` | `98cfdca5bc` | `archive/claude/3d-character-005` | #null null |
