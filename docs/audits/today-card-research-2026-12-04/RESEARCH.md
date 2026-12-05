# Nghiên cứu thẻ Today mới cho ASCND

**Ngày nghiên cứu:** 04/12/2026 (CST)  
**Repo/nhánh:** `dnganhkiet1206/fitness-os`, `native/ios-rewrite`  
**Tip đã kiểm chứng:** `ee50009c69d469e3a068e9c5370bbe81d0c05792`  
**Phạm vi:** nghiên cứu và brief bàn giao; không code app, không PR, không đăng GitHub, không chạy app/simulator.

## 1. Kết luận điều hành

### Khuyến nghị chính

**Không nên thêm một thẻ chủ động độc lập cạnh DailyPlan hero.** Today hiện không còn một “slot trống” của Koa chat coach theo nghĩa kiến trúc. Evidence-Based Planning D4 đã chủ ý thu Today thành:

1. Koa strip
2. DailyPlan hero
3. Your Day

và ghi rõ **“No new proactive card”** (`apps/ios/docs/EVIDENCE_BASED_PLANNING.md:62-71`). Hero hiện đã quyết định buổi hôm nay, có primary action, alternatives `lighter/postpone/makeRest`, lý do low-recovery và “Vì sao?”. Một thẻ riêng cùng đề xuất đổi buổi/tập nhẹ hơn sẽ tạo hai nơi cùng trả lời câu hỏi “hôm nay nên tập thế nào?”, đúng lỗi của Insight/chat cũ đã bị gỡ.

Hướng nên làm là **“Koa Session Check” như một lớp quyết định gắn vào DailyPlan hero** — về thị giác có thể là một vùng/card con ngay dưới nội dung chính của hero, nhưng không phải engine, CTA chính hay nguồn khuyến nghị thứ hai. Nó chỉ xuất hiện khi có quyết định thật trước buổi tập, dùng đúng `DailyPlan` + `TrainingCaution` + `PlanEvidence`, và chỉ *đề xuất* giữ nguyên, tập nhẹ hơn, dời buổi hoặc nghỉ. Người dùng bấm mới thực thi; hệ thống không tự cắt tải.

Nếu Kiệt vẫn muốn một thẻ tách riêng, vị trí ít xấu nhất là **ngay dưới DailyPlan hero, trên Your Day**, hiện có điều kiện và không có primary CTA thứ hai. Nhưng đó là ngoại lệ trực tiếp với D4 và cần Kiệt duyệt lại quyết định kiến trúc, không nên để agent tự suy ra từ yêu cầu “thêm một thẻ”.

### Một câu mục tiêu

> Trước buổi tập đã lên lịch, Koa giúp người dùng quyết định giữ nguyên, tập nhẹ hơn, dời buổi hoặc nghỉ bằng tối đa ba bằng chứng thật, trong một chạm và không tự thay đổi kế hoạch.

### Vì sao không làm thẻ luôn hiện

- Ngày bình thường không có quyết định mới; thẻ luôn hiện sẽ biến thành nhiễu và làm yếu DailyPlan hero.
- Readiness hiện là điểm client tính và ghi vào `daily_logs`, chưa phải server-authoritative truth. Economy/rank/readiness trust E-01–E-05 đang chờ sửa triệt để phía server.
- Dữ liệu thiếu/cũ/một tín hiệu lệch không đủ để kết luận nên giảm tải.
- Koa chat coach đã bị gỡ; thẻ mới không được trở thành chat, AI nudge hay nơi mint thưởng.

## 2. Quy ước bằng chứng

- **Fact code/docs:** đọc trực tiếp tại tip `ee50009c`.
- **Fact chính thức:** hãng tự công bố trong support/newsroom/blog sản phẩm.
- **Fact thứ cấp:** báo chí/review; độ tin cậy thấp hơn, nhất là tính năng beta/sắp ra.
- **Suy luận/khuyến nghị:** nguyên lý áp dụng cho ASCND, không phải hiệu quả đã được đối thủ chứng minh.
- **Chưa verify:** không chạy app/simulator/device, không kiểm dữ liệu production.

Các ngưỡng readiness của đối thủ là quy ước sản phẩm, không phải ngưỡng lâm sàng. Không nguồn chính thức nào trong nghiên cứu công bố đầy đủ trọng số thuật toán hoặc thử nghiệm kết quả độc lập cho thẻ gợi ý.

## 3. Hiện trạng Today tại tip

### 3.1. Cấu trúc và thứ tự render

Đường production: `TodayScreen` nối `TodayController` → `TodayView`; khi có session, `TodayView` đưa `planCard(readiness:)` vào `TodayExtras` như closure `plan` (`TodayScreen.swift:12-30,53-97,99-124`; `TodayView.swift:50-77`). Thân thật nằm ở `TodayExtras.body` (`TodayExtras.swift:153-286`).

Thứ tự khi có session:

| Thứ tự | Khối | Điều kiện/ghi chú |
|---|---|---|
| 1 | Header logo + chuông + avatar | Luôn hiện; chưa có tiêu đề “Today”/ngày (`TodayExtras.swift:154-156,1024-1067`) |
| 2 | `TodayStartCard` người mới | Chỉ session hiện tại; tự ẩn theo logic thẻ (`TodayExtras.swift:157-166`) |
| 3 | Skeleton/lỗi Koa hoặc `TodayDayBlock` | Khi DailyPlan có mặt, Koa ở dạng compact (`TodayExtras.swift:167-205`) |
| 4 | `KoaPauseCard` | Chỉ khi đang tạm nghỉ (`TodayExtras.swift:206-213`) |
| 5 | DailyPlan hero hoặc hero + `TodayOverloadStack` | Sau hero có thể vuốt xem KoaWeekCoach đầu tuần rồi overload/tăng tải (`TodayExtras.swift:216-235,788-794`) |
| 6 | `KoaTrialTodayCard` | Chỉ khi cờ trial bật và có state; docs ghi cờ đang `false` (`TodayExtras.swift:236-247`) |
| 7 | Fallback thẻ buổi tập + readiness row | Chỉ khi không có `dailyPlan/flow` (`TodayExtras.swift:250-254`) |
| 8 | Your Day | Bốn ô Ngủ/Bữa/Nước/Tập + hàng cân nặng (`TodayExtras.swift:256-280`) |
| 9 | `TodayMore` | Luôn render tiêu đề; thực tế tối đa một hàng Activity Rings (`TodayExtras.swift:281-285,543-553`) |

“Ba vùng” là hierarchy sản phẩm, không phải chỉ có đúng ba view. Header, StartCard, PauseCard, stack backs và TodayMore vẫn tồn tại quanh ba vùng chính.

### 3.2. Koa strip và DailyPlan hero

- Khi có DailyPlan, `TodayDayBlock` compact: Koa nhỏ, hạng/Gains, một câu trạng thái ở một số trạng thái; chạm mở phòng Koa (`TodayDayBlock.swift:51-54,130-160,247-293,359-365`).
- Koa lấy mood theo DailyPlan để không khuyên ngược kế hoạch; plan nghỉ chặn pha “đợi tập” (`TodayDayBlock.swift:130-147`).
- Hero nhận result, trạng thái lighter/short, busy/failed, overload hint, primary/alternative callbacks, pause và evidence (`TodayExtras.swift:1201-1211`).
- Hero có một primary button và alternatives dạng text button; đã chọn “Tập nhẹ hơn” thì không mời lại (`TodayPlanHero.swift:109-130,154-156`).
- Stack sau hero theo thứ tự cố định: `KoaWeekCoachCard` đầu tuần, rồi overload/tăng tải (`TodayExtras.swift:788-794`; `TodayOverloadStack.swift:14-18`).

### 3.3. Your Day ordering và cân nặng

Bốn ô cố định là sleep, meal, water, workout (`TodayExtras.swift:1120-1131`). `DayTileOrder.order(Context)` quyết định thứ tự theo thời điểm trong ngày, trạng thái settled/mở, ngày nghỉ và gần giờ ngủ (`DayTileOrder.swift:3-16,75-97,113-140`). UI chỉ áp thứ tự mới khi người dùng không nhìn: rời màn hoặc app vào background (`TodayExtras.swift:277-279,499-501,1128-1131,1163-1168`).

Giờ tập ưu tiên giờ đặt cho đúng thứ trong lịch tuần, rồi TrainingCue, giờ học theo thứ, HabitHours (`TodayExtras.swift:1152-1160`). Hàng cân nặng nằm trong Your Day dưới bốn ô và luôn hiện khi Your Day hiện (`TodayExtras.swift:1170-1177`; `TodayDayCard.swift:63-103,267-310`).

Hệ quả cho thẻ mới: không chèn quyết định buổi tập xuống dưới Your Day. Người dùng có thể đã bấm Start ở hero trước khi nhìn thấy nó.

### 3.4. Dấu vết coach đã gỡ

Cần phân biệt bốn thứ:

1. **Koa’s Week module trên Today** đã gỡ ở PR #952 vì trùng lịch tuần ở nơi khác. `KoaWeekCard` vẫn còn ở phòng Koa; Today body không gọi module tuần.
2. **`KoaWeekCoachCard` đầu tuần** vẫn còn sau hero, hiện Mon–Wed nếu đủ điều kiện và đề xuất tuần nhẹ/lên tạ/giữ nhịp/tạm nghỉ (`TodayExtras.swift:742-850`; `KoaWeekCoach.swift:18-90`). Đây không phải thẻ đã gỡ.
3. **Ask Koa/chat card** còn code `TodayAskKoaCard` nhưng Today không gọi; chỉ còn comment D4/D6 và helper chết (`TodayAskKoaCard.swift:5-47`; `TodayExtras.swift:255,531-541`).
4. **Insight/`TodayCoachSection`** dùng `ai-smart-nudges`, còn code nhưng Today không gọi (`TodayCoachSection.swift:5-11,44-75`; `TodayExtras.swift:248-249`).

Factory `makeSmartNudges`, `makeCoachMemory`, `makeCoachChat` vẫn còn trong AppServices (`AppServices.swift:1531-1535,1559-1572`). Fact chắc chắn là Today không render AskKoa/Insight và RootTabView không còn đường `coachRequest` mở chat. Nghiên cứu không claim toàn app zero call site cho mọi factory.

Thẻ mới phải pure/local, không gọi `ai-coach`, `ai-coach-memory` hoặc `ai-smart-nudges`. `coach_memory` mặc định giữ trên server; D12/D13 để sau.

## 4. Dữ liệu và contract sẵn có

### 4.1. Readiness, recovery và caution

`ReadinessEngine.Input` gồm HRV/RHR hôm nay, ngủ đêm qua, mục tiêu ngủ, nợ ngủ 7 ngày, load 7/28 ngày, ngày tập 28 ngày, soreness, illness, pain và lịch sử HRV/RHR 28 ngày (`ReadinessEngine.swift:14-33`). Result có score, status, explain token, recommendation key, subscores, ACWR, confidence, limitedHistory (`ReadinessEngine.swift:58-90`). Baseline HRV/RHR cần tối thiểu 7 ngày (`ReadinessEngine.swift:117-138`). Ngưỡng status hiện tại: ≥75 green, ≥50 yellow, còn lại red (`ReadinessEngine.swift:193-262`).

`DailyLog` rebuild `daily_logs` từ meals, workout volume, sleep, supplements, biometrics, profile sleep target, biometric history, load, sleep 7 ngày và water (`DailyLog.swift:150-199`). `readinessInput` chọn một họ HRV SDNN hoặc RMSSD, loại hôm nay khỏi baseline, tính load/nợ ngủ và chỉ lấy soreness/illness từ manual rows (`DailyLog.swift:288-358`).

DailyPlan không dùng raw score làm lệnh trực tiếp. Nó dùng `DailyPlan.Recovery` gồm date, level low/normal/high, confident, signals (`DailyPlan.swift:66-89`). Signals thật:

- ngủ <80% mục tiêu;
- HRV thấp hơn baseline ≥15%;
- RHR cao hơn baseline ≥5 bpm;
- baseline tối thiểu 7.

Bằng chứng: `DailyPlanRecovery.swift:7-45`. `TrainingCaution` diễn giải: ill → rest; recovery hôm nay + confident + `suggestsLighter` → lighter; confident và không lệch → none; còn lại unknown (`TrainingCaution.swift:16-48`). `suggestsLighter` cần level low + confident + đúng hôm nay + tối thiểu hai signals (`DailyPlan.swift:81-88`).

Khi DailyPlan hoạt động, hero không hiện điểm readiness trực tiếp. Readiness row chỉ ở fallback plan card; row phân biệt loading/failed/empty/provisional/ready, ghi điểm cũ là stale và không khuyên “tập hết mình” khi chỉ có load (`TodayReadinessRow.swift:35-78`).

**Giới hạn trust:** score client tính và ghi vào `daily_logs`; không phải server-authoritative truth. Thẻ mới không được trình bày score như kết luận tuyệt đối, không mint thưởng và không khẳng định rank/readiness thay server.

### 4.2. Lịch tập và buổi hôm nay

Migration `routine_days.start_time` từ #1072 đã deploy theo #1074. Core đọc giờ đặt qua `DayTileOrder.plannedWorkoutHour(library:on:)` (`DayTileOrder.swift:196-204`). Today dùng giờ này cho ordering Your Day, nhưng chưa đưa vào `DailyPlan.Input` hoặc `DailyPlan.Session`; Session chỉ có `templateId/name/minutes` (`DailyPlan.swift:27-37`). Muốn nói “buổi 18:00”, contract mới phải lấy `plannedWorkoutHour` hoặc mở rộng input.

`DailyPlan.decide` là pure rule, một primary action và tối đa hai alternatives (`DailyPlan.swift:1-25,240-357`). Alternatives hiện có gồm `lighter`, `postpone(to:)`, `makeRest`, `logFree`, `viewSession`, `viewPlan`, `fullSession`, `keepPlan` (`DailyPlan.swift:240-254`). UI thực thi lighter/postpone/makeRest/keepPlan tại `TodayExtras.swift:965-994`.

Không thấy API tên `adjustSession` trong các file Today/DailyPlan/AppServices đã đọc tại tip. `adjustSession` trong tài liệu này là **tên contract đề xuất**, không phải API hiện có. API hiện có là `DailyPlan.Alternative` + callback thực thi trong TodayExtras.

Lighter ngày hiện tại thường bớt một set/bài, không đổi template/tạ/lịch và lưu local theo user/date/template (`LighterSession.swift:3-22,58-67`). Có hai nuance không được mượn ngầm:

- comeback primary có thể tự áp variant lighter/short trước khi start nếu người dùng bấm primary (`TodayExtras.swift:940-955`);
- KoaWeekCoach accept light week có thể giảm tạ theo loadFactor 0.9/0.8 (`KoaWeekCoach.swift:9-12,53-57`).

Thẻ Session Check phải giữ nguyên tắc chỉ đề xuất; người dùng chọn mới áp dụng.

### 4.3. Tải, giấc ngủ, streak/quest

- Session load = RPE × tổng reps; buổi không đo được bị loại khỏi ACWR, không tính 0 (`SessionLoad.swift:1-42`).
- Readiness load dùng ACWR 7/28 và soreness >6 trừ thêm (`ReadinessEngine.swift:161-183`).
- `TrainingCard` tính week sessions/volume/load và trend nhưng Today không render (`TrainingCard.swift:77-110,149-290`; factory `AppServices.swift:1375-1379`).
- Giấc ngủ có `healthNight`, `wakeToday`, `usual`, `habit` (`SleepLog.swift:342-424`); DailyPlan signal chỉ dùng phút ngủ/mục tiêu, không có stage/chất lượng trong evidence (`DailyPlanRecovery.swift:27-31`).
- Streak tính từ ngày có log, freeze lấp chỗ trống trừ hôm nay (`Streak.swift:5-33`). Daily quests gồm workout/recovery/meal/water/sleep/steps (`MascotRules.swift:21-61`).

Không dùng streak/quest/coins để ép tập. Thiếu RPE/reps nghĩa là load unknown, không phải tải nhẹ.

### 4.4. API nên tái dùng

Ưu tiên tái dùng, không tạo engine thứ hai:

1. `DailyPlanSource.result/input`
2. `DailyPlan.decide(Input) -> Result`
3. `TrainingCaution.assess(recovery:ill:today:)`
4. `PlanEvidence.explain(result:input:)`
5. `AppServices.loadDailyPlanData`
6. `AppServices.trainingCaution(userId:today:)` (`AppServices.swift:96-104`)
7. `DayTileOrder.plannedWorkoutHour`
8. `ReadinessBook/ReadinessTrendBook` nếu thật cần hiện số
9. `MascotRoomController.signals/streak/questDone`
10. `WorkoutFlow.setLighterToday/setVariantToday`, `PlanEditor.postpone/makeRest` qua `flow.plan`

## 5. Đối chiếu tài liệu kiến trúc

### Evidence-Based Planning

- Nguồn chính thức cho Today/DailyPlan/Koa, thay Koa proactive card (`EVIDENCE_BASED_PLANNING.md:1-10`).
- Một plan mạch lạc, dữ liệu thật, Koa là visual identity của plan, không chatbot/notification/competing engines (dòng 14-38).
- Data không recommend; `TrainingCaution` không copy/rank/change plan; `DailyPlan.decide` chọn primary action; Koa presentation không thêm recommendation/CTA/nudge (dòng 40-53).
- Hierarchy Koa strip → DailyPlan hero → Your Day; **No new proactive card** (dòng 62-71).
- “Vì sao?” chỉ khi reason từ data, mỗi dòng có value/source/age/rule; không bịa (dòng 79-85).
- Chat retired, `coach_memory` giữ server, không xóa server/edge function nếu chưa quyết riêng (dòng 87-94).
- D12/D13 cần approval riêng (dòng 119-120,122-130).

Điểm chưa khớp hoàn toàn: `TodayMore` vẫn hiện tiêu đề khi rows rỗng; `PlanEvidence.Line` có fact/kind/day nhưng chưa có source/timestamp/age chi tiết (`PlanEvidence.swift:47-52`); header chưa có ngày/Today orientation.

### Advanced UX assessment

- Không rewrite, không thêm parallel motion/haptic/state/consensus systems (`ADVANCED_UX_ENGINEERING_ASSESSMENT.md:8-18`).
- Optimistic UI không hợp economy/rank/readiness trust/server-authoritative outcomes (dòng 26-28).
- Cognitive UX: vấn đề chính là naming/information scent; progressive disclosure ẩn secondary detail, không ẩn primary destination sau nhãn rỗng; không thêm decorative icons để bù text mơ hồ (dòng 30-32).
- IA lớn cần mock/decision trước thay đổi navigation (dòng 64-67).
- Finding liên quan Today: B-01 totals tụt/kẹt sau outbox (dòng 114), B-09 merging bất đối xứng (dòng 122), C-07 More rỗng vẫn hiện tiêu đề (dòng 130), C-10 thiếu tiêu đề/ngày (dòng 133), E-01–E-05 trust/CAS/stale replay (dòng 155-159).

Suy luận: nhãn mơ hồ kiểu “Koa coach” + icon Koa + CTA riêng đi ngược cả hai tài liệu. Nhãn phải nói đúng việc, ví dụ “Buổi hôm nay” và hành động “Tập nhẹ hơn”.

## 6. Trùng lặp và khoảng trống thật

| Nội dung có thể nói | Đã có ở đâu | Mức trùng |
|---|---|---|
| Hôm nay tập buổi gì, bắt đầu | DailyPlan hero primary | Rất cao |
| Tập nhẹ hơn vì recovery thấp | Hero alternative `.lighter` + evidence | Rất cao |
| Dời buổi/đổi ngày nghỉ | Hero `.postpone/.makeRest` | Rất cao |
| Ốm thì nghỉ | DailyPlan/TrainingCaution rest | Rất cao |
| Quay lại sau nghỉ | DailyPlan comeback | Cao |
| Tuần nhẹ/lên tạ | KoaWeekCoachCard | Cao |
| Bài nào tăng tạ/rep | Overload stack | Cao |
| Ngủ/bữa/nước/tập | Your Day + Koa signals | Cao |
| Cân nặng | Hàng cân trong Your Day | Cao |
| Streak/quest/Gains | Koa strip/phòng Koa | Cao |
| Readiness score/subscores | Fallback row, detail, evidence | Trung bình–cao |
| Giờ tập hôm nay trên hero | Chưa hiện; chỉ dùng ordering | **Khoảng trống thật** |
| Source/age của evidence | Chưa đầy đủ trong contract | **Khoảng trống thật** |
| Unknown/stale nói rõ | Caution có unknown, hero chưa luôn nói rõ | **Khoảng trống thật** |
| Feedback một chạm điều cảm biến không thấy | Chưa có contract rõ cho quyết định buổi | **Khoảng trống thật** |

Khoảng trống không biện minh cho một engine mới. Nó biện minh cho việc làm hero rõ hơn: giờ tập, freshness, evidence source/age và feedback có kiểm soát.

## 7. Nghiên cứu đối thủ

### 7.1. Oura — Readiness mới và Advisor Plans

**Fact chính thức.** Readiness view mới rollout dần; Previous Day Activity, Activity Balance và Sleep Balance không còn là contributor. Contributor gom thành Recovery, Sleep, Body Balance, tổng 10 contributor. Trang support cập nhật 02/12/2026. Thang 0–100: 85–100 Optimal, 70–84 Good, 60–69 Fair, 0–59 Pay Attention; dưới 70 có thể hưởng lợi từ ưu tiên nghỉ/hồi phục ở khu vực được chỉ ra. Một số contributor cần khoảng 14 đêm/2 tuần baseline; điểm vẫn tính từ contributor sẵn có.

Nguồn: [Readiness Score](https://support.ouraring.com/hc/en-us/articles/360025589793-Readiness-Score) · [Readiness Contributors](https://support.ouraring.com/hc/en-us/articles/360057791533-Readiness-Contributors)

**Fact thứ cấp.** Báo chí ghi nhận thông báo 03/12/2026 và rollout dần tới khoảng 7/12; diễn giải là buổi tập nặng không tự động nghĩa là kém hồi phục. Không tìm thấy thông cáo chính thức riêng đề ngày 3/12 trong nghiên cứu này. Nguồn: [Gadgets & Wearables, 2026-12-03](https://gadgetsandwearables.com/2026/12/03/oura-readiness-score-activity-removed/)

**Fact chính thức.** Advisor Plans rollout từ 03/11/2026, chỉ tiếng Anh: người dùng hỏi Advisor, Advisor hỏi có muốn tạo plan không, tối đa ba câu hỏi về điều ring không đo được, đưa 2–3 lựa chọn có hành động/tần suất/lý do, người dùng press-and-hold để chọn. Plan tối đa 7 ngày, một plan active, check-in Yes/No trên Today, không phải ngày nào cũng check-in, stop bất cứ lúc nào. Advisor không tạo sets/reps, diet/macro, weight-loss hay medication plan; là wellness guidance, không phải medical advice.

Nguồn: [Oura Advisor support](https://support.ouraring.com/hc/en-us/articles/39512345699219-Oura-Advisor) · [Advisor Plans blog](https://ouraring.com/blog/personalized-plans-with-oura-advisor/)

**Nguyên lý rút ra:** tách **load** khỏi **response** để tránh phạt hai lần; giải thích theo nhóm nguyên nhân so với baseline cá nhân; hành động nhỏ có tần suất; một plan tại một thời điểm; hỏi điều cảm biến không thấy. Điểm yếu: check-in không undo được và điểm ngày đầu chưa dán nhãn độ tin cậy rõ.

**Không áp dụng nguyên xi:** đừng bỏ hẳn activity nếu ASCND thiếu cảm biến qua đêm tương đương Oura. Bài học đúng là hai cột riêng: “hôm qua đã nạp tải gì” và “sáng nay cơ thể phản hồi ra sao”. Đừng biến thẻ Koa thành chat Advisor mở.

### 7.2. WHOOP — Recovery/Strain, Daily Outlook, Proactive Check-Ins

**Fact chính thức.** Strain 0–21; gợi ý khớp Strain theo Recovery: xanh ≥67% có thể High/All Out nếu plan yêu cầu, vàng 34–66% Moderate, đỏ 0–33% Light/active recovery/mobility/rest. Strain Target đặt buổi sáng, theo dõi trong ngày; WHOOP ghi “guidance, not a prescription”, không công bố đầy đủ công thức/trọng số. Nguồn: [How does WHOOP Strain work?](https://www.whoop.com/us/en/thelocker/how-does-whoop-strain-work-101/)

Daily Outlook tóm tắt buổi sáng gồm strain khuyến nghị, hoạt động, khung giờ, thời tiết; người dùng Commit một hoạt động. Day in Review buổi tối đưa bedtime range. Proactive Check-Ins liên hệ ở thời điểm đáng chú ý và giữ im lặng khi không có gì cần hành động. My Memory cho xem/thêm/sửa/xóa ngữ cảnh AI; có opt-out AI và coaching mode không dùng dữ liệu cá nhân.

Nguồn: [WHOOP Coach support](https://support.whoop.com/s/article/How-to-Use-the-AI-Powered-WHOOP-Coach?language=en_US) · [WHOOP AI guidance](https://www.whoop.com/us/en/thelocker/new-ai-guidance-from-whoop/)

WHOOP Humans ra mắt 12/11/2026, chia sẻ metric theo lựa chọn, privacy granular và Stealth Mode. MotionTrace/Strength in Healthspan công bố 01/12/2026, dự kiến tháng 2/2027; tự nhận diện bài/đếm reps nhưng người dùng confirm/correct và vẫn log tay được.

Nguồn: [WHOOP Humans](https://www.whoop.com/us/en/press-center/whoop-launches-whoop-humans-the-most-verifiably-human-social-network/) · [Coming next](https://www.whoop.com/us/en/thelocker/coming-next-2027/)

**Nguyên lý rút ra:** nhịp sáng/tối + sự kiện, im lặng khi không có việc; một hành động Commit; tự động hóa kèm confirm/correct và manual fallback; kiểm soát memory/opt-out.

**Không áp dụng:** trần Strain số học, khuyến khích All Out ngày xanh, social comparison Recovery, proxy sức mạnh bench/squat chưa ship. ASCND đã chốt không xúi tăng tải qua thẻ này.

### 7.3. Apple — Watch Readiness và Health iOS 27.3

**Fact chính thức.** Apple Watch Readiness 0–10 với Recover 0–1, Pace Yourself 2–4, Ready 5–7, Go For It 8–10. Đầu vào gồm activity hôm nay/gần đây, Training Load, vitals ngày/đêm, sleep score và lịch sử. Điểm cập nhật trong ngày. Điều kiện gồm height/weight/age, Activity + overnight vitals, đeo ngủ tối thiểu 7 đêm và ngủ với watch đêm qua. Apple cảnh báo readiness không tính mọi yếu tố và không nên là căn cứ duy nhất cho an toàn tập. Nguồn: [Understand your readiness score](https://support.apple.com/en-us/128112)

Health redesign có Insights tóm tắt trong ngày, For You khuyến nghị theo thói quen, Longevity và Health Age. Tại 03/11/2026, tính năng ở iOS 27.3 developer beta và “roll out later this year”; chưa nên coi là public tại 04/12 nếu không có xác nhận riêng. Nguồn: [Apple Newsroom, 2026-11-03](https://www.apple.com/newsroom/2026/11/redesigned-health-app-expands-language-support/)

Trang pháp lý Apple đề 26/10/2026 nói “Reading Health app data is not available with Siri AI at this time”, trong khi một số nguồn thứ cấp về beta nói Siri trả lời được câu hỏi Health. Trạng thái Siri AI đọc Health vì vậy **chưa verify bằng nguồn chính thức** trong nghiên cứu này. Nguồn: [Apple Health App & Privacy](https://www.apple.com/au/legal/privacy/data/en/health-app/)

**Nguyên lý rút ra:** ngưỡng dữ liệu cứng trước khi có verdict; thang ít giả vờ chính xác; gợi ý theo pattern nhiều ngày; ranh giới wellness rõ.

**Không áp dụng:** Health Age/longevity shame, chat Health Q&A, verdict đổi liên tục giữa ngày cho quyết định buổi tập.

### 7.4. Strava — Instant Workouts

**Fact thứ cấp.** Instant Workouts có carousel gợi ý theo lịch sử, bốn intent Maintain/Build/Explore/Recover, mỗi intent năm workout, refresh thứ Hai, giải thích vì sao gợi ý. Nguồn: [BikeRadar, 2026-01-09](https://www.bikeradar.com/news/strava-instant-workouts)

Review độc lập ghi nhận gợi ý dựa trên run GPS lỗi gần ba tháng trước và route recovery không hợp lý. Một người dùng không đại diện toàn hệ, nhưng cho thấy rủi ro outlier. Nguồn: [DC Rainmaker](https://www.dcrainmaker.com/2026/01/stravas-instant-workouts-actually.html)

**Nguyên lý rút ra:** intent do người dùng chọn và nhịp hết hạn rõ. **Không áp dụng:** carousel 20 lựa chọn, pace chính xác giả tạo, route tự sinh.

### 7.5. Peloton — Personalized Plans và IQ

**Fact chính thức.** Personalized Plans tạo plan tuần mỗi thứ Hai, có rest/recovery, mục tiêu/modality/số ngày/thời lượng/kinh nghiệm do người dùng chọn. Home hiện Today’s plan + workout khuyến nghị + sáu lựa chọn khác; swap class, move days, dismiss banner, opt-out, feedback từng ngày, mark complete/incomplete. Peloton IQ recommendations cần fitness goal và tối thiểu năm workout non-meditation gần đây; Weekly Insights cần tối thiểu ba workout.

Nguồn: [Personalized Plans support](https://support.onepeloton.com/s/article/Peloton-Workouts-Personalized-Plans?language=en_US) · [What Is Peloton IQ?](https://www.onepeloton.com/en-AU/blog/what-is-peloton-iq)

**Nguyên lý rút ra:** một neo “hôm nay”, swap/move/opt-out/feedback, ngưỡng lịch sử tối thiểu. **Không áp dụng:** sáu lựa chọn phụ và độ trễ preference một tuần.

### 7.6. Peloton Strength+

**Fact chính thức.** Workout Generator tạo buổi theo muscle focus, thời lượng, kinh nghiệm, thiết bị; coach-led programs nhiều tuần; swap movement khi máy bận hoặc không muốn tập bài đó. Không tìm thấy readiness/recovery score, thẻ chủ động buổi sáng hay tự giảm tải theo giấc ngủ/HRV trong nguồn chính thức đã tra. Generator là người dùng chủ động yêu cầu.

Nguồn: [Peloton Strength+](https://www.onepeloton.com/strength-plus-app) · [Understanding Strength+](https://support.onepeloton.com/s/article/Peloton-Membership-Understanding-the-Peloton-StrengthPlus-App)

**Nguyên lý rút ra:** khi đề xuất buổi nhẹ hơn, tôn trọng thời gian/thiết bị và cho swap bài. **Không áp dụng:** generator mở thay thẻ quyết định.

### 7.7. Bảng so sánh

| Đối thủ | Nhịp hiện | Hành động chính | Giải thích số | Dismiss/feedback | Thiếu dữ liệu | Tự động hóa |
|---|---|---|---|---|---|---|
| Oura | Score sáng; plan check-in theo hành vi | Một hành vi nhỏ/7 ngày | Nhóm nguyên nhân vs baseline | Yes/No, stop, chỉnh notify; không undo | ~14 đêm một số contributor | Trung bình, cần xác nhận |
| WHOOP | Sáng + tối + sự kiện; im lặng khi không cần | Commit; Strain Target | Recovery% → khoảng Strain | Opt-out/memory; snooze không thấy | Không nêu ngưỡng | Cao |
| Apple | Verdict trong ngày; Insights pattern | Verdict bốn mức | 0–10, nhóm đầu vào | Không thấy chính thức | Cứng 7 đêm | Trung bình–cao |
| Strava | Tuần, refresh thứ Hai | Chọn 1/20 | Why + pace, rủi ro outlier | Rate thứ cấp | Mềm ~3 hoạt động/tháng thứ cấp | Thấp |
| Peloton | Plan thứ Hai + Today’s plan | Workout hôm nay + 6 lựa chọn | Ràng buộc khai báo | Dismiss/swap/move/opt-out | 5 workout | Trung bình |
| Strength+ | Khi người dùng yêu cầu | Generate workout | Sets/reps/thời lượng | Swap movement | Khai báo | Thấp |

## 8. Nguyên lý thiết kế xếp hạng cho ASCND

1. **Chỉ hiện khi có quyết định thật.** Có buổi theo lịch và tín hiệu lệch baseline đủ mạnh/pattern; ngày bình thường im lặng hoặc chỉ xác nhận rất gọn trong hero.
2. **Một hành động chính, đảo ngược được, không tự cắt.** “Tập nhẹ hơn” hoặc “Dời buổi” là đề xuất; “Giữ nguyên” luôn khả dụng. Không xúi tăng tải.
3. **Giải thích bằng 2–3 số thật so với baseline, tách load khỏi response.** Không dựa vào một score client duy nhất; ghi freshness/confidence.
4. **Hỏi một chạm điều cảm biến không thấy.** Mệt/đau/ít thời gian/vẫn ổn; câu trả lời người dùng override điểm số, đặc biệt đau/bệnh.
5. **Thiếu dữ liệu là trạng thái riêng.** Không bịa verdict; nói đang học baseline và chỉ dựa vào lịch + tự báo cáo.
6. **Cap tần suất và hết hạn rõ.** Tối đa một Session Check/ngày, chốt trước buổi, không đổi lời khuyên giữa ngày; dismiss/snooze có thời hạn.
7. **Đóng vòng feedback và undo được.** Sau buổi hỏi cảm nhận một chạm; cho sửa/xóa ngữ cảnh, opt-out thẻ chủ động.
8. **Ranh giới an toàn cứng.** Đau/bệnh/triệu chứng bất thường override score; wellness guidance, không chẩn đoán.
9. **Koa là người đưa tin, không phải chat.** Figure/emotion sẵn có, một câu ngắn, số thật ở lớp chi tiết.
10. **Đo bằng hành vi.** Acceptance, completion buổi đã đổi, dismiss rate, cảm nhận hôm sau; shadow trước khi bật rộng khi trust chưa xong.


## 9. Đề xuất thiết kế: Koa Session Check gắn vào DailyPlan hero

### 9.1. Vị trí và hierarchy

Thứ tự đề xuất:

1. Header
2. StartCard nếu còn điều kiện
3. Koa strip compact
4. PauseCard nếu đang tạm nghỉ
5. **DailyPlan hero + Session Check gắn trong/ngay dưới nội dung chính của hero**
6. KoaTrialTodayCard nếu cờ bật
7. Your Day
8. TodayMore

Session Check không nằm trong stack backs vì quyết định buổi tập không nên ẩn sau vuốt. Không nằm dưới Your Day vì quá muộn. Không nằm trong TodayMore vì nhãn “More” thiếu information scent. Không đặt trên Koa strip vì Koa không được phát recommendation thứ hai.

Về thị giác, agent thiết kế mock hai phương án để Kiệt duyệt:

- **Phương án A — khuyến nghị:** vùng phụ gắn liền hero, cùng một card, một primary action của hero được giữ nguyên; Session Check chỉ thêm evidence + alternative text actions.
- **Phương án B — ngoại lệ D4:** card tách ngay dưới hero, chỉ hiện có điều kiện, không primary CTA thứ hai. Chỉ làm nếu Kiệt duyệt lại “No new proactive card”.

### 9.2. Khi nào hiện, khi nào im lặng

Hiện Session Check khi đồng thời:

- hôm nay có buổi theo lịch hoặc buổi có thể dời;
- chưa bắt đầu/chưa hoàn thành buổi;
- chưa chọn lighter/short;
- có một trong các điều kiện: caution đề xuất lighter/rest/postpone, dữ liệu unknown nhưng quyết định buổi đang chờ, hoặc người dùng mở “Vì sao?”;
- chưa dismiss cho cùng ngày/cùng lý do;
- không đang loading lỗi khiến plan chưa đáng tin.

Im lặng khi:

- ngày nghỉ đã rõ và không có xung đột lịch;
- đã tập xong;
- đã chọn lighter/short;
- hero đã nói đủ và không có evidence/feedback mới;
- dữ liệu bình thường, confident, không lệch baseline;
- người dùng đã giữ nguyên/dismiss hôm nay;
- đang tạm nghỉ dài hạn;
- chỉ có streak/quest/coins làm lý do.

Tối đa một Session Check mỗi ngày. Quyết định chốt trước buổi; không đổi lời khuyên giữa ngày chỉ vì một mẫu mới, trừ người dùng tự báo đau/bệnh hoặc plan thay đổi thật.

### 9.3. Trạng thái nội dung

| Trạng thái | Điều kiện | Nội dung chính | Hành động |
|---|---|---|---|
| Sẵn sàng giữ nguyên | Có buổi, confident, không signal lệch đáng kể | Thường im lặng; nếu hiện do người dùng mở chi tiết thì xác nhận giữ kế hoạch, không xúi nặng hơn | Bắt đầu buổi ở hero; đóng chi tiết |
| Nên nhẹ hơn | Caution lighter: low + confident + hôm nay + ≥2 signals, hoặc người dùng tự báo mệt/ít thời gian | Nêu buổi + giờ nếu có, 2–3 evidence, nói rõ lighter hiện tại bớt set chứ không tự đổi tạ/template | **Tập nhẹ hơn**; Giữ nguyên; Dời buổi nếu DailyPlan cho phép |
| Nên dời/nghỉ | Ill, đau/bệnh tự báo, hoặc DailyPlan result là postpone/rest | Không đề xuất lighter như thỏa hiệp khi ill/đau; nói rõ nghỉ/dời là lựa chọn an toàn hơn | **Dời buổi** hoặc **Nghỉ hôm nay** theo DailyPlan; Giữ nguyên chỉ khi không ill/đau và rule cho phép |
| Thiếu dữ liệu | Caution unknown, baseline <7, stale, thiếu ngủ/HRV/RHR hoặc load unknown | Nói chưa đủ dữ liệu để khuyên đổi buổi; liệt kê thiếu gì; không hiện verdict giả | Giữ kế hoạch; trả lời một chạm mệt/đau/ít thời gian/vẫn ổn; xem cách bổ sung dữ liệu nếu có |
| Chưa có lịch | Không schedule/template hôm nay | Không hiện Session Check; không bịa buổi | Đi qua empty state/plan flow hiện có, không thêm CTA coach |
| Sau buổi tập | Done today | Không còn adjustSession; có thể hiện feedback một chạm riêng nếu Kiệt duyệt phạm vi | Cảm nhận: nhẹ/vừa/nặng/đau; undo; đóng |
| Đã chọn lighter/short | Alternative đã áp dụng | Xác nhận trạng thái trong hero, không mời lại | Bắt đầu buổi; hoàn tác nếu flow hiện có hỗ trợ |
| Loading/lỗi | Plan/recovery chưa load hoặc lỗi | Skeleton/lỗi của hero hiện có; không suy luận | Thử lại theo flow hiện có |

### 9.4. Cấu trúc nội dung trong thẻ/vùng

1. **Nhãn việc:** “Buổi hôm nay” + tên buổi + giờ đặt nếu có. Không dùng “Koa coach”, “AI coach” hay “Insight”.
2. **Một câu đề xuất:** giữ nguyên/nhẹ hơn/dời/nghỉ/chưa đủ dữ liệu.
3. **Tối đa ba evidence chips/dòng:** giá trị thật + baseline/mục tiêu + ngày/freshness. Ví dụ cấu trúc, không phải số mẫu để hard-code: “Ngủ {sleep} · mục tiêu {target}”, “HRV thấp hơn baseline {delta}”, “Nhịp tim nghỉ cao hơn baseline {delta}”.
4. **Một câu hỏi một chạm khi cần:** mệt, đau, ít thời gian, vẫn ổn. Không hỏi lại nếu đã trả lời hôm nay.
5. **Hành động:** một hành động đề xuất nổi bật nhất trong Session Check nhưng không cạnh tranh primary Start của hero; alternative còn lại dạng text button.
6. **Dismiss/snooze:** đóng hôm nay hoặc nhắc lại một lần trước giờ tập.

Không hiện raw readiness score mặc định. Nếu mock muốn hiện score, phải kèm confidence, ngày dữ liệu, provisional/stale và không dùng score làm lý do duy nhất.

### 9.5. Dismiss, snooze và feedback

- **Giữ nguyên:** ghi quyết định cho ngày + template + lý do; không hiện lại cùng lý do hôm đó.
- **Đóng:** ẩn Session Check hôm nay; không phạt streak/quest, không đổi plan.
- **Để sau:** snooze tối đa một lần, tới 60 phút trước giờ tập đã đặt; nếu không có giờ đặt thì không snooze vô hạn, chỉ đóng hôm nay.
- **Lý do một chạm:** mệt / đau / ít thời gian / vẫn ổn. Đau/bệnh chuyển sang rest/postpone và copy an toàn; không chẩn đoán.
- **Undo:** mọi check-in/feedback phải undo được trong cùng phiên và sửa/xóa được sau đó.
- **Opt-out:** Settings có tắt thẻ chủ động; tắt không ảnh hưởng DailyPlan hero/Your Day.
- **Sau buổi:** feedback cảm nhận là phạm vi riêng, chỉ làm nếu Kiệt duyệt; không biến thành chat.

### 9.6. Vai trò Koa

- Dùng `MascotFigureView`/state/emotion hiện có; static mặc định.
- Không pose mới, không 3D, không tái dùng pose cũ lỗi. Mascot Option B và code-drawn reference là chuẩn cho pose tương lai, nhưng thẻ này không cần pose mới.
- Biểu cảm theo mức nghiêm túc: trung tính khi giữ nguyên/thiếu dữ liệu, quan tâm khi nhẹ hơn, nghỉ ngơi khi rest/ill. Agent phải inventory emotion/state thật trong code trước khi mock; không tự invent asset.
- Koa không nói như bác sĩ/huấn luyện viên y khoa, không guilt-trip bằng streak/coins.
- VoiceOver đọc trạng thái + đề xuất; hình Koa là decorative nếu text đã nói đủ.

### 9.7. Chữ mẫu en/vi/es

Đây là copy mẫu cho mock, agent phải đưa vào `Localizable.xcstrings` và kiểm plural/format số theo locale.

| Khóa ý | English | Tiếng Việt | Español |
|---|---|---|---|
| Nhãn | Today’s session | Buổi hôm nay | Sesión de hoy |
| Nhẹ hơn | Consider a lighter session today. | Hôm nay nên tập nhẹ hơn. | Considera una sesión más ligera hoy. |
| Giữ nguyên | Keep today’s plan. | Giữ nguyên kế hoạch hôm nay. | Mantén el plan de hoy. |
| Dời | Move this session to {date}. | Dời buổi này sang {date}. | Mueve esta sesión al {date}. |
| Nghỉ | Rest today. | Hôm nay nên nghỉ. | Descansa hoy. |
| Thiếu dữ liệu | Not enough data to suggest a change. | Chưa đủ dữ liệu để khuyên đổi buổi. | No hay datos suficientes para sugerir un cambio. |
| Hành động nhẹ hơn | Train lighter | Tập nhẹ hơn | Entrenar más ligero |
| Giữ kế hoạch | Keep plan | Giữ nguyên | Mantener plan |
| Để sau | Remind me later | Nhắc lại sau | Recordarme luego |
| Hỏi cảm giác | How do you feel today? | Hôm nay bạn thấy thế nào? | ¿Cómo te sientes hoy? |
| Mệt | Tired | Mệt | Cansado |
| Đau | In pain | Đau | Con dolor |
| Ít thời gian | Short on time | Ít thời gian | Poco tiempo |
| Vẫn ổn | I feel fine | Vẫn ổn | Me siento bien |
| Vì sao | Why? | Vì sao? | ¿Por qué? |

Copy evidence phải dùng số thật và baseline/mục tiêu thật. Không hard-code số ví dụ trong mock thành logic.

### 9.8. Accessibility, motion, haptics

- Heading semantic cho “Buổi hôm nay”; thứ tự VoiceOver: nhãn → đề xuất → evidence → hành động → dismiss.
- Mọi nút tối thiểu 44pt, nhãn hành động nói rõ kết quả; không chỉ icon.
- Dynamic Type: evidence chips/dòng xếp dọc khi chữ lớn, không cắt số/baseline.
- Contrast đạt chuẩn ở light/dark; màu không phải kênh duy nhất để phân biệt nhẹ/nghỉ/thiếu dữ liệu.
- Reduce Motion: không pulse, không scale/impact frame; chuyển trạng thái bằng fade hoặc tức thì theo DSMotion.
- Motion dùng token DSMotion hiện có; không hệ animation song song, không hitstop cho thẻ này.
- Haptics dùng semantic event DSHaptics hiện có cho selection/confirmation khi người dùng chọn; không rung khi thẻ xuất hiện/dismiss. `workoutStarted` heavy 0.9 giữ nguyên.
- Today là tab chính cho haptic theo quyết định, nhưng nghiên cứu code ghi haptic `tab` chưa thấy nối dây; agent không claim đã chạy nếu chưa verify.

## 10. Contract dữ liệu đề xuất

Contract thuần, không AI, không tự mutate:

```swift
struct TodaySessionProposalInput: Sendable, Hashable {
  let date: LocalDate
  let plan: DailyPlan.Result
  let caution: TrainingCaution
  let evidence: PlanEvidence.Explanation?
  let session: DailyPlan.Session?
  let plannedStartMinute: Int?
  let alreadyLighter: Bool
  let alreadyShort: Bool
  let doneToday: Bool
  let dataFreshness: Freshness
  let selfReport: SelfReport?
  let dismissedReason: DismissReason?
}

enum TodaySessionProposal: Sendable, Hashable {
  case none(reason: SuppressReason)
  case keepAsPlanned(evidence: [PlanEvidence.Line])
  case proposeLighter(evidence: [PlanEvidence.Line])
  case proposePostpone(to: LocalDate, evidence: [PlanEvidence.Line])
  case proposeRest(evidence: [PlanEvidence.Line])
  case unknown(missing: [MissingSignal])
}
```

Nguyên tắc:

- Output chỉ là proposal; không gọi `setLighterToday/postpone/makeRest`.
- Ill/đau → không propose training/lighter.
- Unknown/stale/một signal → unknown/suppress, không kết luận an toàn hay nguy hiểm.
- Không dùng raw readiness score làm truth tuyệt đối.
- Không dùng streak/quest/coins để ép tập.
- Không thêm loadFactor giảm tạ trong thẻ ngày.
- Evidence cần source/age/freshness để đạt EBP §5 đầy đủ.
- Dismiss/snooze/self-report lưu theo user + local date + template/reason; có undo/xóa.

## 11. Phương án thay thế

### 11.1. Thẻ tóm tắt ngày thuần thông tin

Nếu readiness trust, evidence source/age hoặc mock cho thấy thẻ chủ động vẫn trùng hero, làm **“Hôm nay” summary** thuần thông tin trong hero/Your Day: buổi + giờ đặt, ngủ đêm qua, trạng thái dữ liệu đủ/thiếu/cũ. Không đề xuất đổi buổi, không CTA mới ngoài Start hiện có.

Ưu điểm: ít rủi ro, không phá D4, lấp khoảng trống giờ tập/freshness. Nhược điểm: không giúp quyết định khi recovery thấp.

Điều kiện chuyển sang Session Check chủ động:

1. E-03 readiness trust có hướng server/shadow rõ và thẻ không phụ thuộc score client tuyệt đối.
2. Evidence contract có source/age/freshness.
3. Baseline coverage đủ để unknown không chiếm đa số ngày có buổi.
4. Shadow mode cho thấy proposal không trùng alternative hero ở phần lớn ngày bình thường.
5. Mock được Kiệt duyệt và simulator QA không làm Today dài/nhiễu hơn.

### 11.2. Chỉ mở rộng “Vì sao?”

Giữ hero nguyên trạng, bổ sung giờ tập + freshness + source/age vào evidence sheet. Đây là phương án tối thiểu nếu Kiệt không muốn bất kỳ vùng mới nào. Nó sửa khoảng trống thật nhưng không thêm feedback một chạm.

### 11.3. Không làm gì thêm

Nếu DailyPlan hero đã đủ trong simulator QA và người dùng không bỏ qua alternative lighter, không thêm thẻ. Bằng chứng code hiện tại ủng hộ khả năng này mạnh hơn giả định “Today thiếu một thẻ coach”.

## 12. Rủi ro và NOT RUN

### Rủi ro

- **Trùng hero:** rủi ro lớn nhất; hai nơi cùng khuyên đổi buổi.
- **Readiness trust:** score client chưa server-authoritative; E-01–E-05 chưa xong.
- **Số client vs server:** daily_logs rebuild phía client, stale/backfill có thể đổi số.
- **Gây phiền:** hiện mỗi ngày, lặp lý do, snooze vô hạn hoặc đổi lời khuyên giữa ngày.
- **Thiếu dữ liệu:** baseline mỏng, HealthKit quyền giới hạn, load unknown bị hiểu thành nhẹ.
- **An toàn:** đau/bệnh bị điểm số override; copy biến wellness thành chẩn đoán.
- **Economy:** streak/quest/coins ép tập hoặc mint thưởng từ client.
- **IA:** nhãn “Koa coach” thiếu scent; thẻ dưới Your Day/TodayMore bị chôn.
- **Koa asset:** pose mới chưa qua Option B/identity gate hoặc tái dùng pose cũ lỗi.

### NOT RUN trong nghiên cứu này

- App/simulator/device thật.
- VoiceOver, Dynamic Type, contrast, Reduce Motion, haptics feel.
- HealthKit/Watch/Supabase production.
- Dữ liệu người dùng thật, acceptance/dismiss rate.
- Code-drawn Koa reference đã vào native tip hay chưa.

## 13. Câu hỏi còn cần Kiệt

1. Có duyệt ngoại lệ D4 cho card tách riêng không, hay chốt Session Check gắn vào hero?
2. Ngày sẵn sàng bình thường: im lặng hoàn toàn hay hiện xác nhận gọn “Giữ nguyên kế hoạch”?
3. Feedback sau buổi tập có nằm trong phạm vi thẻ này không?
4. Snooze một lần tới 60 phút trước giờ tập có đúng ý không?
5. Tự báo đau có luôn chuyển đề xuất sang nghỉ/dời và ẩn “Giữ nguyên” không?

Khuyến nghị của nghiên cứu: gắn vào hero; ngày bình thường im lặng; feedback sau buổi là phạm vi riêng; snooze tối đa một lần; đau/bệnh override và không mời giữ nguyên.

## 14. Nguồn chính

### Code/docs ASCND tại tip `ee50009c`

- `apps/ios/ASCND/Features/Today/TodayExtras.swift`
- `apps/ios/ASCND/Features/Today/TodayPlanHero.swift`
- `apps/ios/ASCND/Features/Today/TodayDayBlock.swift`
- `apps/ios/Packages/ASCNDKit/Sources/ASCNDCore/Today/DailyPlan.swift`
- `apps/ios/Packages/ASCNDKit/Sources/ASCNDCore/Today/TrainingCaution.swift`
- `apps/ios/Packages/ASCNDKit/Sources/ASCNDCore/Today/DailyPlanRecovery.swift`
- `apps/ios/Packages/ASCNDKit/Sources/ASCNDCore/Today/DayTileOrder.swift`
- `apps/ios/docs/EVIDENCE_BASED_PLANNING.md`
- `apps/ios/docs/research/ADVANCED_UX_ENGINEERING_ASSESSMENT.md`

### Đối thủ

- Oura Readiness/Contributors/Advisor: support.ouraring.com; Advisor Plans blog 10/11/2026.
- WHOOP Strain/Coach/AI guidance/Humans/Coming next: whoop.com và support.whoop.com.
- Apple Watch Readiness; Health redesign Newsroom 03/11/2026; Health App & Privacy 26/10/2026.
- Strava Instant Workouts: BikeRadar 09/01/2026 và DC Rainmaker, đều thứ cấp.
- Peloton Personalized Plans/IQ/Strength+: support.onepeloton.com và onepeloton.com.
