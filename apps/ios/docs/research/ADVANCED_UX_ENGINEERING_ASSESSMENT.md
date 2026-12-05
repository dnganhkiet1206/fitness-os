# Advanced UX & Engineering Principles — Assessment and Roadmap

Date: 2026-12-04 (America/Chicago)
Discovery base: `2af808c44859cacf1c490f09bd5438bd675775ef`
Implementation rechecked at: `e15f1598ae49462521769a4d8c0e98cc910359e1`
Scope: native SwiftUI app in `apps/ios`; Community remains locked in Release and was not changed.

## Executive assessment

Discovery produced **76 findings: 0 P0, 19 P1, 36 P2, 21 P3**. There is no evidence for a wholesale rewrite or for adding parallel motion, haptic, state, or consensus systems. The strongest existing foundations are the durable one-lane outbox with at-least-once delivery and idempotent replay, `DSMotion` / `DSHaptics` / `DSPressEffect`, pure logic in `ASCNDCore`, and server-authoritative economy boundaries. The main weaknesses are narrower: lost wakeups and non-atomic optimistic handoffs, a few async operations without a hard completion path, uneven press/information scent, cross-device read-modify-write and stale replay, and tests/gates that can pass without proving the behavior named by the test.

This PR implements one deliberately small slice:

1. **D-04** — `SyncWorker` no longer loses a `kick()` that arrives while `drainCompleted()` is running; a gated regression test proves the late entry is sent without another kick.
2. **B-04 (partial)** — `MealDiaryBook.setServings` applies the absolute servings value optimistically, rolls back the exact phase when the write is not confirmed, prevents a second write while busy, and retries the same absolute value after rollback.
3. **A-01** — celebration and record surfaces use a 350 ms input arm-delay for background/full-surface taps; labelled close and VoiceOver activation/escape remain immediate; auto-dismiss extends to 30 seconds with VoiceOver.
4. **C-03** — the onboarding About CTA now says Continue / Tiếp / Continuar instead of promising the plan before the Apple Health step.
5. **F-03/F-04/F-06** — golden-vector, Watch mirror, and privacy-export tests now fail instead of silently skipping or passing on an empty filtered set.

## Architectural conclusions

### Interaction engineering

Game-feel techniques are useful only where they protect a real input race or clarify a milestone. The celebration arm-delay is the clearest win. Broad hitstop is rejected: freezing buttons, set ticks, rest controls, validation, or destructive actions would fight immediate feedback and accessibility. A very narrow 60–90 ms hitstop at the peak of a record-celebration impact frame remains an experiment, not a default. Impact flashes/shakes are rejected for errors and destructive actions. Coyote-time is rejected for irreversible actions; confirmation, in-flight disabling, and undo where reversible are safer. Input buffering is rejected for navigation/deep links because a buffered tap would execute on a screen the user has not seen. Momentum/velocity projection is rejected for precise weight/reps/ruler controls; snap-to-tick is the better principle.

### Perceived performance and optimistic UI

The outbox already provides the right durability model for record-layer writes. The next perceived-performance work should close visible lies in that model rather than replace it: B-01 (reload pulse after `daily_logs` rebuild), B-02 (dead-entry recovery and per-account seen state), B-03 (interruptible retry sleep), B-05/B-06 (double-submit guards and enqueue-first consistency), and B-07 (a shared skeleton/stale-state primitive used only where content shape is known). Optimistic UI is appropriate for local, reversible, absolute-value edits such as servings. It is not appropriate for economy, rank, readiness trust, or other server-authoritative outcomes.

### Cognitive UX and information architecture

The highest-value IA issues are naming and scent, not missing features: C-01 Performance label, C-02 Settings behind Profile, C-04 “More” containers, and C-05/C-06 icon-only actions. Those need product/design decisions and, for larger navigation changes, a mock for Kiệt before implementation. Progressive disclosure should hide secondary detail, not primary destinations behind empty labels. Decorative icons and glyph reuse should not be added to compensate for unclear text.

### Resilience, liveness, and concurrency

No classic lock-ordering deadlock was found in the discovery scope. The real risks are MainActor reentrancy, lost wakeups, head-of-line blocking, and async operations whose timeout/cancellation path does not actually bound a non-cooperative callee. D-01 HealthKit continuation timeout, D-02 Watch bridge reentrancy, D-03 edge-AI stall classification, D-05 sign-out cleanup deadlines, and D-06/D-07 interruptible sends/retries are the next reliability slice. Every long operation should end in completion, failure, cancellation, or an explicit recovery state; a spinner without escalation is not a recovery path.

### Data correctness

Raft/consensus is rejected for this architecture. The correct tools are idempotency keys, atomic server operations, compare-and-swap/version checks where cross-device edits can lose updates, stale-replay guards based on client event time/version, and server-authoritative economy/readiness rules. E-04 and E-05 are the clearest engineering follow-ups. E-01–E-03 remain owner/server decisions because changing reward, rank, or readiness trust changes product/economy rules; this PR does not change them.

### Test confidence

A green suite must prove behavior happened. F-03/F-04/F-06 are fixed in this PR. F-01 (Deno tests not seen in CI) needs a workflow decision from Kiệt because workflow edits require explicit approval. F-02 (a11y gate exemptions) needs calibrated thresholds rather than `Int.max` ceilings. F-05 and F-07–F-10 should be handled when touching those suites: invariants over print-only perf tests, coverage counters for property/fuzz tests, and no conditional assertions that disappear under noise.

## Prioritized roadmap

### Iteration 1 — correctness and liveness

- B-01: publish a reload pulse after drain rebuild so Today totals cannot dip or stick.
- B-02: dead-entry recovery UX and per-account seen state.
- D-01: HealthKit timeout/cancellation and background completion guarantee.
- D-02: serialize Watch bridge drain; prove no lost or double-applied command.
- D-03: separate edge-AI timeout from offline classification.
- F-01/F-02: owner-approved CI/a11y gate hardening.

### Iteration 2 — perceived performance and interaction consistency

- B-03/B-05/B-06: interruptible retry, profile save guard, enqueue-first logger consistency and double-tap guards.
- B-04 remainder: optimistic delete/grocery/supplement only with per-entity rollback tests.
- A-02/A-03/A-07/A-08/A-09: press coverage, one press curve policy, haptic coalescing, and wiring existing semantic events without adding a parallel system.
- B-07/D-15: skeleton/stale/partial async state primitive.

### Iteration 3 — information architecture

- C-01/C-02/C-04/C-05/C-06/C-08/C-10: label, Settings entry, More containers, icon-only actions, duplicate destinations, and Today orientation. Mock first where navigation shape changes.
- C-09/C-11–C-15: settings grouping, glyph collisions, naming consistency, and onboarding chapter/later-skip language.

### Iteration 4 — distributed correctness

- E-04: CAS/version for cross-device workout edits.
- E-05: stale-replay guard for weight/measurement/sleep/biometrics/plan.
- E-06/E-08/E-13: atomic nutrition writes, recompute CAS based on a version the writer actually sets, and ordering rules for direct writes.
- E-09/E-10: natural-key dedupe and consistent lost-response semantics.
- E-01–E-03/E-11/E-12: owner/server economy and readiness-trust decisions; no client-only rule change.

### Iteration 5 — resilience and test depth

- D-05–D-16: sign-out/cleanup deadlines, StateWriter timeout/retry, cancellation taxonomy, probe bounds, background assertions, GRDB batching, coach stream bounds, jitter, atomic reminder replacement, and Reduce Motion token guarantees.
- F-05/F-07–F-10: perf invariants, differential harness decision, golden subfield checked-counts, fuzz coverage counters, and weak assertion cleanup.

## Owner decisions still open

- Economy, rank, and readiness trust: E-01–E-03. Do not change rules client-side.
- CI workflow coverage for Deno tests: F-01. Workflow edits need Kiệt approval.
- A11y gate thresholds: F-02. Needs calibration against real audit output.
- Navigation/IA shape: C-01, C-02, C-04. Mock/decision before large changes.
- Dead/parked entry product behavior: B-02, B-08, B-10.
- Evidence-Based Planning D12/D13 remain separate owner decisions; this PR does not run migrations or delete server data.

## Risks and NOT RUN

- Simulator and real-device feel for the 350 ms arm-delay, VoiceOver timing, haptics, Dynamic Type, and onboarding flow: **NOT RUN** in this environment.
- HealthKit sync, Watch bridge behavior, production Supabase, Edge Functions, and migrations: **NOT RUN** and not changed by this PR.
- The optimistic servings phase is a display projection; server reload remains the final truth after success. If the server row changed concurrently, the reload can legitimately replace the optimistic value.
- Discovery line references were captured at `2af808c4`; the implemented slice was rechecked at `e15f1598`, but untouched findings should be rechecked before their own PRs.

## Finding register

| ID | Severity | Finding | Status |
|---|---:|---|---|
| A-01 | P1 | Celebration/Record: chạm-là-đóng ngay khi hiện (thiếu input grace) + tự đóng không nới cho VoiceOver | Implemented in this PR |
| A-02 | P1 | Press feedback phủ không đều: 212 `.plain` vs 85 `TodayPressStyle`, `.dsPress` 0 call site, haptic `button` chỉ 13 chỗ | Open |
| A-03 | P2 | Ba đường cong press + Reduce Motion không nhất quán trong cùng `DSPressEffect` | Open |
| A-04 | P2 | OverloadStack: hướng swap lấy từ dấu `dx` thay vì velocity, không chống re-entry, không snap haptic ở ngưỡng | Open |
| A-05 | P2 | KoaPullScene: kéo đóng panel chỉ theo ngưỡng 90pt, không velocity, không rubber-band | Open |
| A-06 | P2 | ExerciseDemo3D: camera dừng chết khi thả (không inertia), clamp cứng pitch/zoom, slider zoom không snap | Open |
| A-07 | P2 | Haptic rung theo từng tick không coalesce: ruler 4pt, stepper gõ phím, chart scrub | Open |
| A-08 | P2 | `setCompleted` rung cả khi bỏ tick; chỉ sống ở focus layout | Open |
| A-09 | P2 | `validationError` + `destructive` + `tab`: event có trong bảng, không nối dây; shake validation chưa tồn tại | Open |
| A-10 | P3 | RestTimer `adjusted` cộng thêm phần lẻ giây do `ceil` (comment và code lệch nhau) | Open |
| A-11 | P3 | KoaFigure tap: không giới hạn thời lượng chạm (giữ lâu rồi thả vẫn tính tap) | Open |
| A-12 | P3 | (cơ hội) — Hitstop 60–90ms duy nhất ở đỉnh impact frame cảnh Koa kỷ lục | Open |
| B-01 | P1 | Tổng ngày tụt tạm thời (có thể kẹt) sau khi outbox gửi xong: `pendingCount` giảm trước khi `daily_logs` dựng lại | Open |
| B-02 | P1 | Bản ghi `dead`: người dùng thật không gửi lại được; cờ "đã thấy" dùng chung mọi tài khoản có thể giấu lỗi | Owner decision / open |
| B-03 | P2 | Một làn + backoff không ngắt được: đầu hàng chậm chặn mọi thứ, `kick`/có mạng lại không đánh thức giấc ngủ retry | Open |
| B-04 | P2 | Sửa/xoá nhật ký bữa + thêm/xoá grocery/supplement: chờ server, khoá toàn cục, không optimistic | Partially implemented in this PR (`setServings` only) |
| B-05 | P2 | Profile save không có guard concurrent; nút mở lại trong lúc đồng bộ tên | Open |
| B-06 | P2 | Cân/ngủ/sinh trắc/đo: online chờ server (khác lớp Ghi nhận), offline double-tap tạo entry trùng | Open |
| B-07 | P2 | Skeleton không có primitive dùng chung; spinner toàn màn là mặc định, submitting overlay chết | Open |
| B-08 | P3 | StateWriter: intent khôi phục chỉ gửi khi màn chủ mở; sign-out xoá intent im lặng | Owner decision / open |
| B-09 | P3 | Today merging bất đối xứng: nước chỉ tăng, bữa/ngủ phụ thuộc outbox trong bộ nhớ | Open |
| B-10 | P3 | Hàng đỗ (parked) không trần; SyncStrip chỉ ở màn tập, chữ dead còn placeholder | Owner decision / open |
| C-01 | P1 | "Performance" là nhãn tab duy nhất không dịch và không tự giải thích | Owner decision / open |
| C-02 | P1 | Settings chôn sau Profile; avatar hứa "Profile", không hứa "Settings" | Owner decision / open |
| C-03 | P1 | Onboarding: nút "See my plan" không dẫn tới plan | Implemented in this PR |
| C-04 | P1 | "More / Thêm" là thùng chứa không scent ở cả Nutrition lẫn Progress; "All tools" chỉ còn ~2 ô | Owner decision / open |
| C-05 | P2 | Nút tròn icon-only ở đầu trang: Weekly Review, History, Diary, 7-day không có nhãn chữ, và Weekly Review biến mất theo trạng thái server | Open |
| C-06 | P2 | Nút ⇄ đổi thứ tự trang: hành vi bền vững ẩn sau glyph không nhãn | Open |
| C-07 | P2 | "More about today" luôn hiện tiêu đề kể cả khi rỗng; khi có nội dung chỉ có 1 hàng | Open |
| C-08 | P2 | Trùng lối vào cùng đích với tên khác nhau (History, Diary, Trends) | Open |
| C-09 | P2 | Settings: phân mục không đều — có mục có header, mục không; "Appearance" lặp hai lần | Open |
| C-10 | P2 | Today không có tiêu đề "Today"/ngày; brand thay thế định hướng thời gian | Open |
| C-11 | P3 | Icon tái sử dụng chéo miền làm loãng nghĩa (glyph collision) | Open |
| C-12 | P3 | MuscleGrid: 10 ô icon người que gần giống nhau, nhãn chữ mới là thông tin thật | Open |
| C-13 | P3 | Naming lệch nhỏ: "Training" vs "Workouts", "Movement" vs "Steps", "Deload" chưa dịch vi | Open |
| C-14 | P3 | Progress hero và Results list là hai bản đồ của cùng 6 nhóm, xếp chồng nhau | Open |
| C-15 | P3 | Onboarding: thanh chapter biến mất ở welcome/ready, và "later/skip" ba nghĩa ba chữ | Open |
| D-01 | P1 | ) HealthKit: continuation không timeout/cancel → `running` kẹt vĩnh viễn, background completion không bao giờ gọi | Open |
| D-02 | P1 | ) WatchPhoneBridge: `drain()` reentrant — lệnh mới bị xoá, lệnh cũ có thể áp hai lần | Open |
| D-03 | P1 | ) Edge AI không-stream bị trần 25s của StallRecovery và bị báo là "offline" | Open |
| D-04 | P1 | ) SyncWorker lost-wakeup: `kick()` trong lúc `drainCompleted()` bị nuốt | Implemented in this PR |
| D-05 | P2 | ) `SessionStore.signOut` timeout bằng task-group không bound được việc không hợp tác huỷ; cleanup tuần tự không deadline | Open |
| D-06 | P2 | ) StateWriter: send không timeout/retry, `clear()` không huỷ được lượt đang bay | Open |
| D-07 | P2 | ) SyncWorker chờ retry không ngắt được; head-of-line chặn cả làn; load/persist hỏng không có lịch thử lại | Open |
| D-08 | P2 | ) Cancellation bị phân loại thành offline ở mọi tầng | Open |
| D-09 | P2 | ) `probeAI` chặn đường khởi động tới ~28s; retry không phân biệt loại lỗi; huỷ không dừng vòng lặp | Open |
| D-10 | P2 | ) Không có background assertion cho outbox/health ngoài HK completion; drain bị iOS đóng băng giữa chừng | Open |
| D-11 | P2 | ) GRDB: persist/load toàn bộ hàng đợi mỗi bước (O(n²)), undecodable đếm lại toàn bộ, StateWriter ghi đồng bộ trên MainActor | Open |
| D-12 | P2 | ) Coach stream: session `.shared` bỏ qua StallRecovery, không có trần tổng, buffer không giới hạn | Open |
| D-13 | P3 | ) Retry không jitter; reachability dò mỗi 5s × 2 probe vô hạn khi offline | Open |
| D-14 | P3 | ) `replaceAll` nhắc nhở không nguyên tử: xoá tất cả rồi mới thêm từng cái | Open |
| D-15 | P3 | ) DSAsyncState không có trạng thái stale/partial và loading không tự leo thang | Open |
| D-16 | P3 | ) Synchronous-done race trong reachability/prober; animation token không tự tôn trọng Reduce Motion | Open |
| E-01 | P1 | SEC-01 còn mở: claim thưởng không kiểm chứng hoàn thành; khoá `streak` mồ côi vẫn mint | Owner decision / open |
| E-02 | P1 | SEC-02 còn mở + grant không idempotent ở tầng API | Owner decision / open |
| E-03 | P1 | SEC-04/SEC-05: rank và readiness không có nguồn sự thật phía server | Owner decision / open |
| E-04 | P1 | Sửa buổi tập cross-device: read-modify-write không CAS, khe mất update còn mở | Open |
| E-05 | P1 | Last-writer-wins theo thứ tự đến: replay cũ đè giá trị mới hơn (weight/measurement/sleep/biometrics/plan) | Open |
| E-06 | P2 | Nutrition: bữa+món và tổng bữa không nguyên tử ở đường ghi trực tiếp | Open |
| E-07 | P2 | Outbox: head-of-line blocking và mã lỗi "vĩnh viễn" biến bản ghi thành dead | Open |
| E-08 | P2 | Daily recompute CAS dựa vào `updated_at` mà hàng ghi không tự đặt | Open |
| E-09 | P2 | Trùng lặp theo khoá tự nhiên: cùng một buổi/bữa ghi hai máy thành hai bản ghi | Open |
| E-10 | P2 | Ngữ nghĩa mất-phản-hồi không nhất quán giữa các RPC economy | Open |
| E-11 | P3 | Biên ngày của economy theo UTC, cửa sổ claim rộng hơn một ngày | Open |
| E-12 | P3 | Balance/XP tính bằng SUM/COUNT toàn sổ dưới advisory lock | Open |
| E-13 | P2 | Ghi trực tiếp ngoài outbox: thứ tự với hàng đợi và offline không xác định | Open |
| F-01 | P1 | ) 73 Deno test của supabase/functions không thấy job CI nào chạy | Owner decision / open |
| F-02 | P1 | ) Gate a11y tự miễn contrast/dynamicType/textClipped + "không kiểm xong" bị bỏ qua | Owner decision / open |
| F-03 | P2 | ) Golden rest-timer/workout-state tự bỏ qua khi thiếu file; registry runner chỉ là chuỗi | Implemented in this PR |
| F-04 | P2 | ) WatchMirrorTests: 8 guard-case else-return nuốt assertion còn lại | Implemented in this PR |
| F-05 | P2 | ) KoaPerfTests: 2 test print-only + 1 assertion có điều kiện | Open |
| F-06 | P2 | ) PrivacyTests: allSatisfy trên filter có thể rỗng cho workout_sessions | Implemented in this PR |
| F-07 | P3 | ) DifferentialHarness không chạy trong CI thường và tự im lặng khi thiếu DIFF_OUTPUT | Open |
| F-08 | P3 | ) Golden subfield `continue` + source-scan guard yếu | Open |
| F-09 | P3 | ) Property/fuzz thiếu coverage-counter — generator co lại thì invariant vẫn xanh | Open |
| F-10 | P3 | ) Assertion yếu dạng disjunction/conditional cục bộ (mẫu, không phải tổng số) | Open |
