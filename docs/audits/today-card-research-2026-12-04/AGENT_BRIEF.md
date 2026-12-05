# Brief bàn giao agent: Koa Session Check trên Today

## 1. Nhiệm vụ

Thiết kế và, chỉ sau khi Kiệt duyệt mock, implement **Koa Session Check** cho màn Today của ASCND: một lớp quyết định gắn vào DailyPlan hero, giúp người dùng trước buổi tập đã lên lịch quyết định giữ nguyên, tập nhẹ hơn, dời buổi hoặc nghỉ bằng tối đa ba bằng chứng thật.

Đây **không** phải thẻ Koa chat coach trở lại, không phải AI nudge, không phải engine khuyến nghị thứ hai và không tự cắt tải.

Repo: `dnganhkiet1206/fitness-os`  
Nhánh nền: `native/ios-rewrite`  
Tip nghiên cứu đã kiểm chứng: `ee50009c69d469e3a068e9c5370bbe81d0c05792`  
Agent phải kiểm lại tip khi bắt đầu và ghi SHA thực tế trong kế hoạch/PR.

## 2. Quyết định đã chốt, không mở lại

- ASCND native SwiftUI; RN đã bỏ, không parity.
- Community khóa Release; không mở đường Community mới.
- Koa 2D-only; Mascot Option B; pose mới theo code-drawn reference đã duyệt và identity gate; không tái dùng pose cũ lỗi. Thẻ này không cần pose mới.
- Koa chat coach/Insight đã gỡ khỏi Today. Không gọi `ai-coach`, `ai-coach-memory`, `ai-smart-nudges`.
- Kế hoạch Koa proactive #1071 đã bị Evidence-Based Planning thay thế. Đọc `apps/ios/docs/EVIDENCE_BASED_PLANNING.md`.
- D12/D13 để sau. `coach_memory` mặc định giữ trên server; không xóa dữ liệu server/Edge Function.
- Thẻ chỉ đề xuất `adjustSession`: giữ nguyên, tập nhẹ hơn, dời buổi hoặc nghỉ. Người dùng bấm mới thực thi. Không tự cắt tải, không tự giảm tạ, không xúi tăng tải.
- Economy/rank/readiness trust đang sửa triệt để phía server E-01–E-05. Điểm readiness client không phải sự thật tuyệt đối; thẻ không mint thưởng, không khẳng định rank/readiness thay server.
- Lịch giờ tập theo thứ #1072 đã có và đã deploy.
- Today là tab chính cho haptic; `workoutStarted` heavy 0.9 giữ nguyên.
- Luật plan-first: trình kế hoạch + mock cho Kiệt duyệt trước khi code. Art/Koa mock cũng phải duyệt trước.

## 3. Hiện trạng code phải tôn trọng

Today hiện theo hierarchy Koa strip → DailyPlan hero → Your Day. Evidence-Based Planning D4 ghi **“No new proactive card”** tại `apps/ios/docs/EVIDENCE_BASED_PLANNING.md:62-71`.

File/điểm neo chính tại tip nghiên cứu:

- `apps/ios/ASCND/Features/Today/TodayExtras.swift:153-286` — thứ tự render Today.
- `apps/ios/ASCND/Features/Today/TodayExtras.swift:216-235,788-794` — hero và stack KoaWeekCoach/overload.
- `apps/ios/ASCND/Features/Today/TodayExtras.swift:965-994` — thực thi alternative lighter/postpone/makeRest/keepPlan.
- `apps/ios/ASCND/Features/Today/TodayExtras.swift:1094-1177` — Your Day, ordering, cân nặng.
- `apps/ios/ASCND/Features/Today/TodayPlanHero.swift:109-130,154-156` — một primary button + alternatives; đã lighter thì không mời lại.
- `apps/ios/ASCND/Features/Today/TodayDayBlock.swift:51-54,130-160,247-293,359-365` — Koa strip compact và mood theo plan.
- `apps/ios/Packages/ASCNDKit/Sources/ASCNDCore/Today/DailyPlan.swift:240-357` — pure decide và alternatives.
- `apps/ios/Packages/ASCNDKit/Sources/ASCNDCore/Today/TrainingCaution.swift:16-48` — ill/lighter/none/unknown.
- `apps/ios/Packages/ASCNDKit/Sources/ASCNDCore/Today/DailyPlanRecovery.swift:7-69` — signals ngủ/HRV/RHR và trainingState.
- `apps/ios/Packages/ASCNDKit/Sources/ASCNDCore/Today/DayTileOrder.swift:196-204` — giờ tập đã đặt theo thứ.
- `apps/ios/docs/research/ADVANCED_UX_ENGINEERING_ASSESSMENT.md:30-32,114,122,130,133,155-159` — information scent, Today findings, trust.

Fact quan trọng:

- Hero đã có primary action, `.lighter/.postpone/.makeRest`, reason và evidence. Không tạo recommendation/CTA cạnh tranh.
- `adjustSession` chưa phải API hiện có. API hiện có là `DailyPlan.Alternative` + callback trong TodayExtras.
- Lighter ngày hiện tại thường bớt một set/bài, không đổi template/tạ/lịch (`LighterSession.swift:3-22,58-67`).
- `DailyPlan.Session` chưa có giờ bắt đầu; lấy giờ từ `DayTileOrder.plannedWorkoutHour` hoặc mở rộng contract có kiểm soát.
- Readiness score client tính/ghi `daily_logs`; DailyPlan dùng recovery signals/confidence, không nên dùng raw score làm lệnh.
- AskKoa/Insight còn code nhưng Today không render. Không hồi sinh chúng.

## 4. Phương án thiết kế yêu cầu mock

Mock bắt buộc hai phương án, khuyến nghị A:

### A. Session Check gắn vào DailyPlan hero — khuyến nghị

- Cùng một card/hero; Session Check là vùng phụ ngay dưới nội dung chính.
- Giữ một primary Start của hero.
- Session Check thêm evidence, trạng thái dữ liệu và alternative text actions.
- Chỉ hiện khi có quyết định thật.

### B. Card tách ngay dưới hero — chỉ khi Kiệt duyệt ngoại lệ D4

- Nằm giữa hero và Your Day.
- Chỉ hiện có điều kiện.
- Không primary CTA thứ hai.
- Không nằm trong stack backs, dưới Your Day hoặc TodayMore.

Mock phải gồm light/dark, Dynamic Type lớn, VoiceOver order, Reduce Motion và các trạng thái ở mục 6. Không code trước khi Kiệt duyệt mock + phương án A/B.

## 5. Nguyên tắc sản phẩm

1. Chỉ hiện khi có quyết định thật; ngày bình thường im lặng.
2. Một hành động đề xuất rõ nhất; “Giữ nguyên” luôn khả dụng trừ ill/đau theo rule an toàn.
3. Giải thích bằng 2–3 số thật so với baseline/mục tiêu, tách load khỏi response.
4. Không dựa vào một readiness score client duy nhất; ghi freshness/confidence.
5. Hỏi một chạm điều cảm biến không thấy: mệt/đau/ít thời gian/vẫn ổn.
6. Thiếu dữ liệu là trạng thái riêng; không bịa verdict.
7. Tối đa một Session Check/ngày; chốt trước buổi; không đổi lời khuyên giữa ngày.
8. Dismiss/snooze/feedback undo được; có opt-out.
9. Đau/bệnh/triệu chứng bất thường override score; wellness guidance, không chẩn đoán.
10. Koa là người đưa tin, không phải chat; không guilt-trip bằng streak/coins.

## 6. Trạng thái bắt buộc

| Trạng thái | Điều kiện | Hành vi |
|---|---|---|
| Sẵn sàng giữ nguyên | Có buổi, confident, không lệch đáng kể | Mặc định im lặng; nếu mở chi tiết thì xác nhận giữ kế hoạch, không xúi nặng hơn |
| Nên nhẹ hơn | Caution lighter hoặc tự báo mệt/ít thời gian | Đề xuất Tập nhẹ hơn; Giữ nguyên; Dời nếu DailyPlan cho phép |
| Nên dời/nghỉ | Ill, đau/bệnh tự báo, hoặc DailyPlan postpone/rest | Đề xuất Dời/Nghỉ; không dùng lighter làm thỏa hiệp khi ill/đau |
| Thiếu dữ liệu | Unknown/stale/baseline mỏng/thiếu signal | Nói chưa đủ dữ liệu, liệt kê thiếu gì, hỏi một chạm |
| Chưa có lịch | Không schedule/template | Không hiện Session Check, không bịa buổi |
| Sau buổi | Done today | Không adjustSession; feedback cảm nhận chỉ nếu Kiệt duyệt phạm vi riêng |
| Đã lighter/short | Alternative đã áp dụng | Xác nhận trong hero, không mời lại |
| Loading/lỗi | Plan/recovery chưa sẵn sàng | Dùng skeleton/lỗi hiện có, không suy luận |

Suppress khi ngày nghỉ đã rõ, đã tập xong, đã dismiss cùng lý do hôm nay, đang tạm nghỉ dài hạn, hoặc chỉ có streak/quest/coins làm lý do.

## 7. Nội dung và copy

Cấu trúc:

1. Nhãn “Buổi hôm nay” + tên buổi + giờ đặt nếu có.
2. Một câu đề xuất.
3. Tối đa ba evidence dòng/chip: giá trị thật + baseline/mục tiêu + ngày/freshness.
4. Câu hỏi một chạm khi cần.
5. Hành động đề xuất + Giữ nguyên/Dời/Nghỉ theo DailyPlan.
6. Đóng/Để sau.

Không dùng nhãn “Koa coach”, “AI coach”, “Insight”. Không hiện raw readiness score mặc định. Nếu hiện score, kèm confidence/date/provisional/stale.

Copy mẫu, phải vào `Localizable.xcstrings` đủ en/vi/es và kiểm plural/format:

| Ý | English | Tiếng Việt | Español |
|---|---|---|---|
| Nhãn | Today’s session | Buổi hôm nay | Sesión de hoy |
| Nhẹ hơn | Consider a lighter session today. | Hôm nay nên tập nhẹ hơn. | Considera una sesión más ligera hoy. |
| Giữ nguyên | Keep today’s plan. | Giữ nguyên kế hoạch hôm nay. | Mantén el plan de hoy. |
| Dời | Move this session to {date}. | Dời buổi này sang {date}. | Mueve esta sesión al {date}. |
| Nghỉ | Rest today. | Hôm nay nên nghỉ. | Descansa hoy. |
| Thiếu dữ liệu | Not enough data to suggest a change. | Chưa đủ dữ liệu để khuyên đổi buổi. | No hay datos suficientes para sugerir un cambio. |
| Tập nhẹ hơn | Train lighter | Tập nhẹ hơn | Entrenar más ligero |
| Giữ kế hoạch | Keep plan | Giữ nguyên | Mantener plan |
| Để sau | Remind me later | Nhắc lại sau | Recordarme luego |
| Hỏi cảm giác | How do you feel today? | Hôm nay bạn thấy thế nào? | ¿Cómo te sientes hoy? |
| Mệt/Đau/Ít thời gian/Vẫn ổn | Tired / In pain / Short on time / I feel fine | Mệt / Đau / Ít thời gian / Vẫn ổn | Cansado / Con dolor / Poco tiempo / Me siento bien |
| Vì sao | Why? | Vì sao? | ¿Por qué? |

Không hard-code số ví dụ thành logic. Evidence phải traceable tới input/rule.

## 8. Dismiss, snooze, feedback

- Giữ nguyên: ghi user + local date + template + reason; không hiện lại cùng lý do hôm đó.
- Đóng: ẩn hôm nay; không phạt streak/quest, không đổi plan.
- Để sau: snooze tối đa một lần tới 60 phút trước giờ tập đã đặt; không có giờ đặt thì chỉ đóng hôm nay.
- Tự báo đau/bệnh: chuyển rest/postpone, copy an toàn, không chẩn đoán.
- Undo mọi check-in/feedback; sửa/xóa được sau đó.
- Settings opt-out thẻ chủ động; tắt không ảnh hưởng hero/Your Day.
- Feedback sau buổi là phạm vi riêng, chờ Kiệt duyệt.

## 9. Koa, accessibility, motion, haptics

- Dùng `MascotFigureView`/state/emotion hiện có, static mặc định. Inventory asset/state thật trước mock; không invent pose/emotion.
- Không pose mới/3D/pose cũ lỗi. Koa decorative nếu text đã nói đủ cho VoiceOver.
- Heading semantic; VoiceOver order nhãn → đề xuất → evidence → hành động → dismiss.
- Nút tối thiểu 44pt, nhãn nói rõ kết quả, không chỉ icon.
- Dynamic Type lớn: evidence xếp dọc, không cắt số/baseline.
- Contrast light/dark đạt chuẩn; màu không phải kênh duy nhất.
- Reduce Motion: không pulse/scale/impact; dùng DSMotion token hiện có.
- Haptics: semantic DSHaptics hiện có cho selection/confirmation khi chọn; không rung khi xuất hiện/dismiss. Không đổi `workoutStarted` heavy 0.9.
- Không hệ motion/haptic/state song song.

## 10. Contract dữ liệu

Tái dùng `DailyPlanSource.result/input`, `DailyPlan.decide`, `TrainingCaution.assess`, `PlanEvidence.explain`, `AppServices.loadDailyPlanData`, `AppServices.trainingCaution`, `DayTileOrder.plannedWorkoutHour`, và callback thực thi hiện có.

Contract thuần đề xuất:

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

Quy tắc:

- Proposal không tự gọi `setLighterToday/postpone/makeRest`.
- Ill/đau không propose training/lighter.
- Unknown/stale/một signal không kết luận nên nhẹ hơn.
- Không raw score làm truth tuyệt đối.
- Không streak/quest/coins ép tập.
- Không loadFactor giảm tạ trong thẻ ngày.
- Evidence bổ sung source/age/freshness nếu contract hiện tại thiếu.
- Dismiss/snooze/self-report theo user + local date + template/reason, undo/xóa được.

## 11. File dự kiến chạm

Chỉ sau mock được duyệt. Danh sách dự kiến, agent phải xác nhận tại tip thực tế:

- `apps/ios/Packages/ASCNDKit/Sources/ASCNDCore/Today/TodaySessionProposal.swift` — file core thuần mới nếu cần.
- `apps/ios/Packages/ASCNDKit/Sources/ASCNDCore/Today/PlanEvidence.swift` — source/age/freshness nếu cần.
- `apps/ios/Packages/ASCNDKit/Sources/ASCNDCore/Today/DailyPlan.swift` — chỉ mở rộng nếu thật cần, tránh đổi decide contract.
- `apps/ios/ASCND/Features/Today/TodayExtras.swift` — wiring planned minute/suppress/callback; tránh phình logic trong file lớn.
- `apps/ios/ASCND/Features/Today/TodayPlanHero.swift` — render Session Check gắn hero.
- `apps/ios/ASCND/Features/Today/PlanEvidenceSheet.swift` — nếu evidence contract đổi.
- `Localizable.xcstrings` liên quan Today/DailyPlan — en/vi/es.
- Tests core mới và tests hiện có liên quan.
- `apps/ios/docs/CONSTRAINTS_AND_DEFERRED.md` nếu chạm hạn chế/việc hoãn.

Không chạm Community, RN, coach chat/AI Edge Functions, mascot pose assets, economy/RPC, migration D12/D13, workflow CI nếu không có duyệt riêng.

## 12. Tiêu chí nghiệm thu

1. Mock A/B được Kiệt duyệt trước code; nếu chọn B, có ghi nhận ngoại lệ D4.
2. Ngày bình thường confident không hiện thẻ chủ động gây nhiễu.
3. Lighter chỉ đề xuất khi caution/self-report đủ điều kiện; người dùng bấm mới áp dụng.
4. Ill/đau không đề xuất tập/lighter.
5. Unknown/stale/thiếu baseline không hiện verdict giả.
6. Không nhân đôi alternative hero đã có; tối đa một primary Start.
7. Giờ tập chỉ hiện khi có `start_time` thật; không bịa giờ.
8. Evidence traceable, có source/age/freshness hoặc ghi rõ giới hạn được Kiệt duyệt.
9. Dismiss/snooze/self-report undo/xóa được; opt-out hoạt động.
10. Copy en/vi/es đầy đủ, không `Text(verbatim:)` cho chuỗi user-facing.
11. VoiceOver/Dynamic Type/contrast/Reduce Motion đạt checklist mock; phần chưa chạy ghi NOT RUN.
12. Không gọi ai-coach/ai-coach-memory/ai-smart-nudges; không economy/migration/deploy.
13. CI xanh trên đúng head nếu mở PR; merge commit, không squash/force-push/main; chỉ merge PR của chính agent theo quyền được giao.

## 13. Test bắt buộc

Pure logic, không vacuous:

- Ill + planned session → không proposal tập/lighter.
- Unknown/stale/low confidence → unknown/suppress.
- Một signal lệch → không propose lighter.
- Hai signals + low + confident + hôm nay → propose lighter.
- Đã lighter/short/done/rest/loading → suppress.
- Hero đã có lighter/postpone → không nhân đôi alternative.
- Planned start minute nil/rest day → không bịa giờ; có giờ → đúng phút.
- Evidence traceable tới input, không thêm fact ngoài rule.
- Proposal decide không mutate plan/load/template/schedule.
- Dismiss cùng ngày/lý do suppress; ngày mới hoặc lý do mới xét lại.
- Snooze tối đa một lần và hết hạn đúng.
- Self-report đau override score; undo khôi phục trạng thái trước.
- Property test: mọi DailyPlan × caution × done/lighter cho tối đa một proposal và không trái ill/rest.
- i18n keys en/vi/es tồn tại, placeholder/plural đúng.
- Your Day ordering không đổi sau log; settle chỉ khi không nhìn.

Tái dùng nền `DailyPlanTests`, `DailyPlanPropertyTests`, `TrainingCautionTests`, `PlanEvidenceTests`, `DayTileOrderTests`, `RoutineStartTimeTests`, `LighterSessionTests` nếu còn tại tip.

## 14. Rủi ro và NOT RUN

Rủi ro chính: trùng hero, readiness trust chưa xong, số client stale/backfill, gây phiền, baseline mỏng, đau/bệnh bị score override, streak/coins ép tập, nhãn thiếu scent, pose Koa chưa qua gate.

NOT RUN mặc định nếu agent không có môi trường thật: simulator/device, VoiceOver thật, Dynamic Type/contrast trên máy, Reduce Motion, haptics feel, HealthKit/Watch/Supabase production, dữ liệu người dùng thật. Không claim đã test các phần này nếu chưa chạy.

## 15. Ngoài phạm vi

- Chat coach trở lại hoặc LLM conversation trên Today.
- Tự cắt tải/tự giảm tạ/xúi tăng tải.
- Economy/rank/reward rule, mint thưởng từ thẻ.
- Community, share card/social comparison.
- Health Age/longevity, chẩn đoán y khoa.
- Migration D12, xóa dữ liệu D13, deploy Edge Function.
- Pose Koa mới, 3D, generator workout mở, carousel nhiều lựa chọn.

## 16. Phương án dự phòng

Nếu mock/evidence cho thấy Session Check vẫn trùng hero hoặc trust chưa đủ, làm thẻ tóm tắt ngày thuần thông tin trong hero/Your Day: buổi + giờ đặt, ngủ đêm qua, trạng thái dữ liệu đủ/thiếu/cũ; không đề xuất đổi buổi và không CTA mới ngoài Start hiện có.

Chỉ chuyển sang Session Check chủ động khi E-03 có hướng server/shadow rõ, evidence có source/age/freshness, baseline coverage đủ, shadow mode chứng minh không trùng hero ngày bình thường, và mock được Kiệt duyệt.

## 17. Câu hỏi agent phải hỏi Kiệt trước code

1. Phương án A gắn hero hay B card tách riêng ngoại lệ D4?
2. Ngày sẵn sàng bình thường im lặng hay hiện xác nhận gọn?
3. Feedback sau buổi có trong phạm vi không?
4. Snooze một lần tới 60 phút trước giờ tập có đúng ý không?
5. Đau tự báo có luôn ẩn “Giữ nguyên” và chuyển nghỉ/dời không?

Khuyến nghị nghiên cứu: A; im lặng ngày bình thường; feedback sau buổi riêng; snooze tối đa một lần; đau/bệnh override.
