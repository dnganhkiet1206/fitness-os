# RPE Data Contract and SwiftUI Audit

**Status:** RPE provenance fixes and UI labels implemented in PR #1103; CI verification is pending on the current PR head. No production migration or deployment was performed.
**Branch reviewed:** `fix/health-metrics-integrity` (PR #1103), based on `native/ios-rewrite`.
**Review date:** 2026-12-09.

## 1. Purpose

RPE is user-provided training evidence, not a decorative workout statistic. ASCND must preserve the distinction between a prescribed target and an athlete's reported effort at every persistence, calculation, and presentation boundary.

The UI should keep Weight and Reps primary. RPE remains secondary, compact, and editable through one interaction point per set.

## 2. Canonical meanings

| Value | Meaning | Eligible for measured internal load? | Presentation |
|---|---|---:|---|
| `actual` | User explicitly reports RPE for an individual completed set | Yes | “Actual” / “Thực tế” |
| `self_reported` | User explicitly reports one RPE for the whole session | Yes | “Self-reported” / “Tự báo cáo” |
| `planned` | RPE inherited from the training prescription; not reported effort | No | “Planned” / “Mục tiêu” |
| `NULL` / unknown | Legacy row or provenance cannot be established | No | Do not present the number as measured effort |

These sources are not interchangeable. A session-level RPE is not a per-set RPE. A planned value must never be silently promoted to actual effort.

## 3. Data path reviewed

### Per-set workout flow

- `WorkoutDay.sessionSets` uses `progress.rpe[key]` as actual only when the explicit `progress.rpeActual[key]` marker is true; otherwise it uses `remotePlannedRpe[key]`, `remoteUnknownRpe[key]`, or `PlannedSet.plannedRpe` as appropriate.
- Old local day-state RPE values without an explicit actual marker are not guessed: incomplete-set values are cleared, while completed-set values are preserved as unknown. New per-set RPE reports are accepted only after completion.
- `WorkoutSessionController.adoptRemote()` checks `rpe_actual == true` before writing to `progress.rpe`. A remote planned value is retained separately in `remotePlannedRpe`, so a later revision preserves the exact value without promoting it to actual. Legacy remote values with no `rpe_actual` flag are retained in `remoteUnknownRpe`; `SessionSet.rpeIsKnown` ensures the revision omits the missing flag instead of writing `false` and inventing a Planned classification. Unknown session-level provenance is serialized as SQL `NULL` (never the literal string `unknown`, which the database constraint rejects). Per-set RPE entry is accepted only after the set is completed; legacy incomplete-set values are cleared and ambiguous completed-set values are retained as Unverified on load.
- PR #1103 adds `SessionSet.rpeIsActual` and persists it as `sets[].rpe_actual`.
- `WorkoutSessionRecord` writes `session_rpe_source` and chooses an actual non-warm-up set RPE when one exists; otherwise the value remains a planned fallback unless an explicit session-level report is supplied.
- `DayState.loggedRpeSource` persists session-level provenance across local reloads. Remote `self_reported` and `actual` sources survive append/revision; legacy rows without source remain local `unknown` and serialize as SQL `NULL` rather than being upgraded.
- Warm-up sets are excluded from measured load.

### Manual workout flow

- `ManualLogController` has a session-level RPE control and a `rpeTouched` flag.
- Its default value (7) is not evidence of a user report. Only an explicit change sets `rpeTouched = true`.
- Manual logging does not collect per-set RPE; it records the session-level value as `self_reported` only when touched. Otherwise it remains `planned`.

### Training load

- `SessionLoad.load(session)` in PR #1103 accepts only `actual` and `self_reported`.
- `planned`, missing provenance, and legacy `NULL` rows are excluded from measured internal load.
- `SessionLoad.totalReps` excludes warm-up rows.
- Migration `20261209120000_workout_rpe_provenance.sql` adds nullable `workout_sessions.session_rpe_source`. Legacy rows remain unknown; do not backfill a guessed source.

## 4. SwiftUI display inventory

| Surface | Current implementation | Audit result | Required behavior |
|---|---|---|---|
| Active Workout — collapsed set row | `WorkoutView.setLine` | Implemented: RPE number plus localized Actual / Planned label | Keep Weight and Reps primary; retain one editor path |
| Active Workout — expanded set editor | `WorkoutView.rpeMenu` | Implemented: chip shows value plus source; menu remains the only edit control | Keep this single interaction path; do not add a second picker |
| Manual Log | `ManualLogView` + `EffortPicker` | Implemented: the single session-level picker labels untouched default as Planned and a changed value as Session-reported | Keep one session-level control; the default 7 is not a report until explicitly changed |
| Today — Training Card / Latest workout | `TrainingCard.Latest` and `TrainingCardView.latest` | Implemented: source carried from query and shown beside the latest session RPE | Keep unknown explicitly marked Unverified; never count it as measured load |
| Workout History — Session Detail header | `SessionDetail` + `SessionDetailView.summary` | Implemented: session source is carried and labeled Actual / Session-reported / Planned / Unverified | Keep session RPE separate from per-set RPE |
| Workout History — individual set rows | `SessionDetail.SetLine` + `SessionDetailView.setRow` | Implemented: per-set source is parsed from `rpe_actual`; legacy missing flags are Unverified | Do not infer provenance from a numeric value |
| Post-workout Summary | `WorkoutSummaryView` | Does not currently expose a clearly sourced session-RPE metric | If added, source must be carried from the finished record; never infer from the display value |
| Weekly Review | `WeeklyReviewView` | No RPE-specific presentation found in the reviewed Swift source | No change required unless a future RPE metric is introduced |

## 5. Important correctness finding

**Resolved in this PR: remote-session adoption no longer promotes planned RPE to actual.**

Before the fix, `WorkoutSessionController.adoptRemote()` copied any valid `sets[].rpe` into `progress.rpe` without checking `rpe_actual`. A later revision could then rewrite a planned value as actual. The controller now stores explicitly reported set RPE only in `progress.rpe` and stores adopted planned values in `remotePlannedRpe`. Regression tests cover the planned value surviving a reload and append without changing its source.

The session-level preservation seam is also addressed: `DayState` now persists `loggedRpeSource`, and revisions preserve `self_reported` independently of per-set RPE. Regression tests cover a remotely adopted self-reported session through reload and append.

## 6. UI and interaction rules

1. Weight and Reps remain the primary set values. RPE is secondary.
2. For a completed set with a user-entered RPE, show the number plus a small “Actual” label.
3. For a set with only a prescription value, show the number plus “Planned” and make clear it is a target, not a result.
4. A per-set RPE may be recorded only after that set is marked complete.
5. If provenance is missing or unknown, label it “Unverified”; do not treat it as measured effort.
6. Keep exactly one RPE editing control per set. The compact row may open the editor; the editor owns the single RPE menu.
7. Session RPE must be visually separate from set RPE and carry its source label.
8. Avoid a complex color system. Use text labels and the number; do not use color alone to encode provenance.
9. Respect localization (English, Vietnamese, Spanish), Dynamic Type, VoiceOver, and the existing ASCND design system.

## 7. Implementation plan

### P0 — Correctness before presentation
- [x] Gate remote adoption on `rpe_actual == true` before assigning a per-set override.
- [x] Preserve `session_rpe_source` across remote adoption, local reload, and revision.
- [x] Keep adopted remote planned RPE in a separate local field so revisions retain the server value without treating it as actual.
- [x] Preserve missing legacy `rpe_actual` as unknown through revision; do not rewrite it as `false`.
- [x] Persist an explicit local `rpeActual` marker; ambiguous legacy local overrides are not promoted to actual.
- [x] Add regression tests for planned remote rows, self-reported session RPE, and per-set source parsing.

### P1 — Model and presentation
- [x] Carry session provenance into `TrainingCard.Latest`.
- [x] Extend `SessionDetail` and set-line models with session and per-set provenance.
- [x] Add compact localized labels to Active Workout, Training Card, and Session Detail (English / Vietnamese / Spanish).
- [x] Keep Manual Log's single session-level control and its existing session-level wording; do not add a second RPE control.

### P2 — Verification
- [ ] Confirm the three Swift package test suites required by `apps/ios/docs/AGENT_SESSION.md` on the final PR head.
- [ ] Confirm the quality gate and iOS CI on the final PR head.
- [ ] Build and inspect the affected SwiftUI surfaces in simulator at standard and accessibility text sizes, including VoiceOver labels.
- [ ] Mark simulator/device work as NOT RUN if the environment cannot perform it. No production migration or deployment is authorized by this audit.

## 8. Acceptance matrix

| Scenario | Expected source | UI | Training Load |
|---|---|---|---|
| User changes RPE for a completed set | `actual` | “RPE N · Actual” | Included (non-warm-up reps only) |
| Only program RPE exists | `planned` | “RPE N · Planned” | Excluded |
| Manual session RPE explicitly changed | `self_reported` | “Session RPE N · Self-reported” | Included |
| Manual RPE left at default | `planned` | Target label only | Excluded |
| No RPE or legacy source unknown | SQL `NULL` / unknown | No RPE value, or an explicit “Unverified” label on legacy set values | Excluded |
| Warm-up set has RPE | Set provenance may be retained | Label according to provenance | Excluded from load |

---

## Tiếng Việt

### 1. Mục đích

RPE là bằng chứng về mức gắng sức do người tập cung cấp, không phải một chỉ số trang trí. ASCND phải giữ rõ ranh giới giữa mức RPE được chương trình chỉ định và mức gắng sức người dùng thực sự báo cáo.

Weight và Reps vẫn là thông tin chính. RPE là thông tin phụ, gọn, có thể chỉnh sửa qua một điểm tương tác duy nhất cho mỗi set.

### 2. Ý nghĩa nguồn dữ liệu

- **actual:** người dùng chủ động nhập RPE cho một set đã hoàn thành.
- **self_reported:** người dùng chủ động tự đánh giá RPE cho toàn bộ buổi tập.
- **planned:** RPE lấy từ chương trình tập; đây là mục tiêu, không phải trải nghiệm thực tế.
- **NULL / unknown:** dữ liệu cũ hoặc không xác định được nguồn; không được trình bày con số đó như RPE thực tế.

### 3. Kết quả audit giao diện

- **Active Workout:** dòng set hiện số RPE nhưng chưa nói đó là Actual hay Planned. Chip chỉnh sửa nằm trong editor; dòng gọn mở editor. Giữ cơ chế một điểm tương tác, không thêm picker thứ hai.
- **Manual Log:** có một picker cho Session RPE. Giá trị mặc định 7 không được xem là người dùng báo cáo cho tới khi họ chủ động thay đổi.
- **Today / Training Card:** PR #1103 đã đưa `session_rpe_source` vào câu truy vấn, nhưng `TrainingCard.Latest` chưa mang source và giao diện vẫn hiển thị “effort N/10” chung chung.
- **Workout History / Session Detail:** cả RPE buổi và RPE từng set đang hiển thị mà chưa mang nhãn nguồn tương ứng.
- **Workout Summary:** hiện chưa có chỉ số Session RPE được trình bày rõ ràng kèm nguồn.
- **Weekly Review:** chưa tìm thấy phần hiển thị RPE riêng trong SwiftUI được rà soát.

### 4. Lỗi đã được xử lý trong PR

`adoptRemote()` hiện chỉ đưa RPE vào `progress.rpe` khi `rpe_actual == true`. RPE Planned từ server được giữ riêng trong `remotePlannedRpe`, nên vẫn hiển thị đúng số gốc nhưng không bị tính là mức gắng sức thực tế khi revision.

`session_rpe_source` được lưu vào `DayState.loggedRpeSource`; vì vậy `self_reported` cấp độ buổi được giữ qua lần mở app và revision. Không biến Session RPE thành RPE của một set.

### 5. Trạng thái nghiệm thu

1. Actual có nhãn “Tự chấm theo set”.
2. Planned có nhãn “Theo kế hoạch”.
3. Session RPE `self_reported` có nhãn “Tự chấm cả buổi” và đứng riêng với RPE từng set.
4. Source không rõ được gắn nhãn “Chưa xác minh”; không được đưa vào Training Load. Cờ `rpe_actual` bị thiếu ở dữ liệu cũ phải tiếp tục bị thiếu, không được ghi lại thành `false`. RPE cũ trong local day-state không có marker Actual phải được xem là chưa xác minh. `session_rpe_source` không xác định phải được ghi là SQL `NULL`, không phải chuỗi `unknown`.
5. Không cho nhập RPE từng set trước khi set hoàn thành.
5. Không nhân đôi control RPE.
6. Không dùng màu sắc làm phương tiện duy nhất để phân biệt nguồn.
7. Chưa deploy migration hoặc thay đổi production.

### 6. Phạm vi của tài liệu

Tài liệu này ghi lại hiện trạng source tại ngày 09/12/2026 và hợp đồng dữ liệu cần tuân theo. Đây là audit/specification, chưa phải bằng chứng rằng các lỗi được nêu đã sửa hoặc UI đã được kiểm thử trên simulator/iPhone thật.
