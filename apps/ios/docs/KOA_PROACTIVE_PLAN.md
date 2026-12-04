# [ĐÃ THAY THẾ] Kế hoạch: thẻ Koa chủ động, cá nhân hoá

> **Superseded on 04/12/2026 by [`EVIDENCE_BASED_PLANNING.md`](EVIDENCE_BASED_PLANNING.md) (decision D1).**
> Nothing in this plan was implemented. KoaBrief, the KoaMoment engine, the 13 moment types (§5), the four-layer
> behavioural learning (§3), the daily carousel and the AI-copy phase (§8 GĐ4) are **not** to be built.
>
> Vì sao thay: (1) một engine đề xuất thứ hai cạnh Daily Plan sẽ nói ngược Daily Plan (ví dụ: đang ốm mà thẻ vẫn gợi
> đạm sau tập); (2) dữ liệu bên dưới sai ở các chỗ đã kiểm (đạm thiếu bữa đọc là 0, HRV cũ mang giờ mới, đau cơ bị
> hàng HealthKit che); (3) check-in sáng và câu Koa thêm bề mặt thay vì bớt; (4) AI viết câu không tạo giá trị mà
> thêm rủi ro. Phần còn giá trị được giữ trong hướng mới: bỏ chat (D6), bỏ TellKoa (D7), trang quyền riêng tư cho
> dữ liệu AI (D6), "Vì sao?" có bằng chứng (§5 của tài liệu mới). Bản gốc giữ dưới đây làm lịch sử.

---

Trạng thái gốc: đề xuất, chờ Kiệt duyệt (03/12/2026) — **đã thay thế 04/12**. Chưa có dòng code nào theo kế hoạch này.
Mock: [`docs/design/mocks/koa-proactive-card.html`](design/mocks/koa-proactive-card.html).
Đọc kèm: `PRODUCT_DECISION_V1.md` (Daily Plan theo luật, quy tắc dùng AI), `CONSTRAINTS_AND_DEFERRED.md`.

## 1. Vấn đề và quyết định đề xuất

- **Chat Koa Coach** là một ô chat chung. Nó không thắng được ChatGPT / Claude (model mạnh hơn), tốn tiền AI mỗi câu, và dễ thành lời khuyên sức khoẻ sai mà app phải chịu. → **Bỏ.**
- **"Koa nhớ gì"** (bảng `coach_memory`) chủ yếu phục vụ chat; người dùng đọc không được gì. → **Bỏ khỏi giao diện.** Thay bằng trang "Koa biết gì về bạn" trong Cài đặt (xem §6), là nơi xem và xoá những gì app học được.
- **"Ghi hôm nay" bằng lời** (TellKoa) khó hiểu, trùng với các nút ghi một chạm. → **Bỏ** (Kiệt đã định bỏ).
- **Thay bằng một thẻ Koa chủ động** ở đúng chỗ thẻ "Hỏi Koa" đầu Hôm nay. Koa tự nói **một** điều đáng chú ý nhất cho **riêng** người này, ở **lúc này**, kèm **một** nút làm luôn. Không gõ chữ.

Lợi thế duy nhất của AI trong ASCND so với ChatGPT là **biết dữ liệu của người dùng**. Kế hoạch này dùng lợi thế đó mà không cần chat.

## 2. Nguyên tắc (không được phá)

1. **Luật quyết định, AI chỉ viết câu.** Điều cần nói, con số và hành động do luật chọn từ dữ liệu thật. AI, nếu bật (§8, giai đoạn 4), chỉ viết lại câu. Câu AI phải chứa đúng các số trong `facts`; sai thì dùng câu mẫu.
2. **Không bịa.** Thiếu dữ liệu thì không nói, hoặc nói rõ là chưa đủ dữ liệu (`PRODUCT_DECISION_V1`: quy tắc bắt buộc).
3. **Đề xuất, không tự đổi.** Mọi thay đổi kế hoạch hay tải tập cần người dùng chấp nhận (`PRODUCT_DECISION_V1`: Readiness không tự cắt tải). Mock trạng thái ② sẽ đổi từ "Koa đã chỉnh / Giữ như cũ" sang "Koa đề xuất / Đổi buổi".
4. **Một điều mỗi lúc, một nút chính.** Tối đa 3 điều trong ngày, xếp hạng; điều đã làm hay đã bỏ qua thì không quay lại trong ngày.
5. **Không AI vẫn chạy đủ.** Mọi câu có bản mẫu en / vi / es trong `Localizable.xcstrings`.
6. **Không trừng phạt, không gây áp lực.** Theo luật Koa (`PRODUCT_DECISION_V1` §3): không nhắc mất mát, không chuỗi ngày, không chê.
7. **Dữ liệu cá nhân ở trên máy** (giai đoạn 1–3). Không bảng mới, không migration, không deploy. Mọi thứ app học được thì người dùng xem và xoá được (§6).

## 3. Cá nhân hoá: bốn lớp hiểu người dùng

Cá nhân hoá có nghĩa là **cùng một ngày, hai người khác nhau nhận hai điều khác nhau**, và **cùng một người, Koa nói khác dần theo những gì họ phản hồi**.

### Lớp 1 — Hồ sơ (đã có)
| Tín hiệu | Nguồn trong code | Dùng để |
|---|---|---|
| Mục tiêu (giảm mỡ / tăng cơ / duy trì / khoẻ hơn) | `Profile`, `Onboarding` (`goal`) | chọn chủ đề ưu tiên: đạm và tạ cho tăng cơ, calo và bước chân cho giảm mỡ |
| Trình độ tập, mức vận động | `Onboarding` (`trainingLevel`, `activityLevel`) | giọng và độ chi tiết: người mới thì một bước nhỏ, người lâu năm thì số tạ / RPE |
| Lịch tuần | `WeekPlanning`, `StarterPrograms`, `DayOverrides` | biết hôm nay có buổi gì, ngày nghỉ đã đặt |
| Mục tiêu calo / đạm / nước / cân | `NutritionToday`, `WeightTrendBook.goalKg` | mức thiếu / đủ |
| Ngôn ngữ, đơn vị | `AppPreferences` | câu và số |

### Lớp 2 — Thói quen học được (một phần đã có)
| Tín hiệu | Nguồn | Mới cần thêm |
|---|---|---|
| Giờ thật làm từng việc (ăn, uống, tập, ngủ) | `HabitHours` (mô hình cá nhân trên máy, `ascnd_personal_model_v1`) | dùng để chọn **lúc** nói: nhắc bữa tối đúng giờ người này hay ăn, không phải 18:00 cố định |
| Ngày trong tuần hay lỡ buổi | `WorkoutHistory` + lịch | **mới:** `KoaHabits.missRate(weekday)`; lỡ ≥ 50% thứ Hai trong 6 tuần → đề xuất buổi ngắn / dời |
| Độ dài buổi thật so với kế hoạch | `WorkoutSession` (giờ bắt đầu–kết thúc) | **mới:** gợi ý "buổi 30 phút" cho người hay bỏ dở |
| Bài hay bị bỏ / đổi | `PlanEdits`, `SessionRevisionMerge` | **mới:** không gợi ý lại bài người này luôn bỏ |
| Tiến bộ tạ, kỷ lục | `OverloadPlan`, `PersonalRecordBook`, `LastPerformance` | khen đúng chỗ ("Bench +2,5 kg so với 3 tuần trước") |
| Giờ ngủ quen | `KoaBedtime`, `HabitHours.sleep` | nhắc đi ngủ theo giờ quen, không theo giờ chung |

### Lớp 3 — Trạng thái hôm nay (đã có)
| Tín hiệu | Nguồn |
|---|---|
| Giấc ngủ đêm qua, 3 đêm gần nhất | `DailyLog`, `HealthSync` |
| Phục hồi (HRV, nhịp tim nghỉ, có nền ≥ 7 ngày) | `ReadinessEngine` (bỏ qua chiều thiếu, không bịa) |
| Đau cơ, ốm, cờ đau | `ReadinessInput.sorenessToday / illness / painFlagMax` (đã có ô ghi ở `LogBiometricsView`) |
| Tải tập 7 / 28 ngày (ACWR) | `SessionLoad` |
| Đã ăn / uống / cân / tập hôm nay | `DayCheckIn`, `TodayDay`, `NutritionToday` |
| Việc chính của hôm nay | `DailyPlan` (luật GĐ1), `KoaWeekCoach` (đầu tuần) |
| Đang tạm nghỉ | `KoaPause` |

### Lớp 4 — Phản hồi với Koa (mới, là phần "hiểu người dùng hơn")
- Mỗi điều Koa nói ghi lại: **loại**, **đã làm / bỏ qua / không phản hồi**, **giờ**.
- **Luật học đơn giản, giải thích được (không ML):**
  - Loại nào bị bỏ qua 3 lần liền thì hạ ưu tiên 14 ngày; làm theo thì giữ.
  - Check-in buổi sáng: lưu câu trả lời theo ngày. Nếu "Hơi mệt" ≥ 3 lần trong 7 ngày và ngủ < 6,5 h thì ưu tiên chủ đề giấc ngủ thay vì tạ.
  - Người dùng chọn "Đừng nhắc điều này" trên một loại → tắt loại đó (xem lại được ở §6).
- Lưu trên máy, cùng chỗ với `HabitHours`. Đăng xuất thì xoá như mô hình cá nhân hiện có.

### Ví dụ: cùng thứ Hai 17:40, ba người
| Người | Dữ liệu | Koa nói |
|---|---|---|
| An, mới tập, giảm mỡ | 4.100 bước, hay đi bộ tối | "Còn 2.900 bước nữa là đủ mục tiêu. Đi bộ 25 phút sau bữa tối nhé." [Nhắc lúc 19:30] |
| Bình, tập 3 năm, tăng cơ | đạm 88 / 150 g, hôm nay tập Upper A | "Còn thiếu 62 g đạm. Bữa tối gợi ý: cá hồi + cơm." [Ghi bữa này] |
| Chi, bận, hay lỡ thứ Hai | thứ Hai lỡ 4/6 tuần, chưa tập | "Thứ Hai thường khó với bạn. Làm bản 25 phút của Full Body A nhé?" [Tập bản ngắn] |

## 4. Thiết kế kỹ thuật

### 4.1 Lõi (ASCNDCore, thuần, test được)
- **`Koa/KoaBrief.swift`** (mới): `KoaBrief.moments(_ input: KoaBriefInput, now: Date) -> [KoaMoment]`.
  - `KoaBriefInput` gom: kết quả `DailyPlan`, các tín hiệu lớp 1–3, `KoaHabits` (lớp 2 mới), `KoaFeedback` (lớp 4).
  - `KoaMoment`: `kind` (enum, §5), `priority`, `facts: [Fact]` (số + nguồn + đơn vị, dùng cho "Vì sao?"), `primary: Action`, `secondary: Action?`, `copyKey` + tham số.
  - Thuần: không đọc mạng, không đọc đồng hồ (nhận `now`), nên test được mọi luật.
- **`Koa/KoaHabits.swift`** (mới): tỉ lệ lỡ theo thứ, độ dài buổi thật, bài hay bỏ. Tính từ lịch sử đã tải, cache theo ngày.
- **`Koa/KoaFeedback.swift`** (mới): ghi và đọc phản hồi, luật hạ ưu tiên, danh sách loại bị tắt. Lưu `UserDefaults` theo `userId` (như `HabitHours`).
- Doc comment mở đầu bằng **một đoạn tiếng Anh** (luật AGENTS.md cho kiểu lõi).

### 4.2 Giao diện (app)
- **`Features/Today/TodayKoaCard.swift`** (mới), thay `TodayAskKoaCard` và thẻ Insight trong `TodayCoachSection`. Giữ ảnh, khung tối và gradient của thẻ cũ (thiết kế của Kiệt).
  - Trạng thái: check-in sáng → đề xuất → "Koa nhận thấy" (vuốt ngang ≤ 3) → xong ngày.
  - Mỗi điều có nút chính + "Vì sao?" + menu ⋯ ("Đừng nhắc điều này").
- **Sheet "Vì sao?"**: liệt kê `facts` (số, nguồn, cách tính). Không văn dài.
- **Check-in sáng** ghi vào chỗ đã có (đau cơ / ốm của `ReadinessInput`), không tạo bảng mới. "Đau cơ" hỏi tiếp một bước: nhóm cơ.
- Chạm nút chính dùng luồng có sẵn: mở buổi tập (`WorkoutFlow`), mở ghi bữa với món điền sẵn (`LogMealView(prefill:)`), đặt nhắc (`Reminders`), dời buổi (`Reflow`).

### 4.3 Gỡ bỏ (cùng đợt, có ảnh trước / sau cho Kiệt)
- Màn chat (`Features/Assistant/CoachChatView.swift` và lối vào), nút Koa trên thanh Ghi nhanh, route `.chat`.
- "Koa nhớ gì" (route `.memory`, ô trong "Tất cả công cụ").
- TellKoa (`Features/TellKoa/`, lối "Ghi cả ngày" còn lại trong thẻ Hôm nay của bạn).
- **Không** xoá bảng `coach_memory` hay edge function: đó là deploy / migration, cần Kiệt duyệt riêng. Giao diện ngừng gọi `ai-coach`, `ai-coach-memory`, `ai-smart-nudges`.
- Mã lõi không còn dùng (`CoachQuickReply`, `SpokenLog`…) xoá sau khi gate xanh. Kiểm phụ thuộc trước: `TodayCoachSection`, widget, nhắc việc có thể đang đọc `SmartNudges`.

## 5. Danh mục điều Koa nói (bản đầu, xếp theo ưu tiên)
| # | Loại | Khi nào (luật) | Nút chính | Cá nhân hoá |
|---|---|---|---|---|
| 1 | `checkIn` | sáng, chưa trả lời hôm nay, có buổi hoặc ngày tập | các chip trả lời | ẩn nếu người này bỏ qua 3 sáng liền; hỏi lại sau 7 ngày |
| 2 | `adjustSession` | đau cơ đúng nhóm cơ của buổi hôm nay, hoặc ngủ < 6 h hai đêm liền + phục hồi thấp **đủ chắc** | Đổi buổi / Tập nhẹ hơn | dùng `LighterSession`, `Reflow`; người mới thì đề xuất nghỉ hẳn |
| 3 | `shortSession` | ngày hay lỡ (lớp 2) và chưa tập sau giờ quen tập | Tập bản ngắn | độ dài theo buổi thật gần đây |
| 4 | `resume` | luật ④ của `DailyPlan` (quay lại sau ≥ 3 ngày) | Bắt đầu | giảm tạ theo `KoaWeekCoach` |
| 5 | `protein` | mục tiêu tăng cơ / duy trì, sau giờ ăn trưa quen, thiếu ≥ 30 % | Ghi bữa gợi ý | món lấy từ món người này hay ăn |
| 6 | `calories` | mục tiêu giảm mỡ, gần giờ ăn tối quen, đã vượt hoặc còn rất thiếu | Xem bữa | không chê; chỉ nói số |
| 7 | `water` | sau 15:00, < 50 % mục tiêu | + lượng quen dùng | lượng nút = lượng người này hay bấm |
| 8 | `steps` | mục tiêu giảm mỡ / khoẻ, còn thiếu, còn ≥ 2 h trước giờ ngủ quen | Nhắc đi bộ lúc … | giờ đề xuất = giờ trống quen |
| 9 | `pr` | vừa có kỷ lục / lên tạ trong 48 h | Xem tiến bộ | chỉ bài người này tập thường |
| 10 | `weighIn` | đã lâu chưa cân (`TodayDay.showsWeighIn`) và mục tiêu có cân | Ghi cân | ẩn với người tắt |
| 11 | `sleep` | gần giờ ngủ quen, mai có buổi nặng | Nhắc đi ngủ | giờ theo `KoaBedtime` |
| 12 | `dayDone` | xong hết việc hôm nay | (không ép) | khen đúng điều người này làm được |
| 13 | `weekStart` | thứ Hai, `KoaWeekCoach` có đề xuất | Nhận đề xuất | như thẻ đầu tuần hiện có |

## 6. Quyền riêng tư: "Koa biết gì về bạn" (Cài đặt › Quyền riêng tư)
- Liệt kê những gì app **học được**, bằng câu dễ hiểu: "Bạn hay tập lúc 18:00", "Thứ Hai bạn thường bận", "Bạn đã tắt nhắc uống nước".
- Mỗi dòng xoá được; có nút "Xoá hết và học lại".
- Đây là chỗ thay "Koa nhớ gì": minh bạch, ngắn, và có ích (người dùng sửa được chỗ app hiểu sai).
- Dữ liệu `coach_memory` cũ trên server: chưa xoá. Cần Kiệt quyết (giữ / xoá hàng loạt = thay đổi dữ liệu thật, phải duyệt).

## 7. Đo (giai đoạn 4 của `PRODUCT_DECISION_V1`)
- Theo loại: tỉ lệ làm theo / bỏ qua / tắt.
- Tỉ lệ trả lời check-in sáng.
- Tỉ lệ hoàn thành buổi theo kế hoạch trước và sau (chỉ số chính của quyết định V1).
- Ghi bằng `Telemetry` hiện có, không thêm SDK.

## 8. Giai đoạn và tiêu chí xong
| GĐ | Việc | Xong khi | Cần Kiệt |
|---|---|---|---|
| 0 | Kiệt duyệt kế hoạch, mock bản 2 (sửa ② thành đề xuất), trả lời §9 | có trả lời trên #527 | ✔ |
| 1 | `KoaBrief` + `KoaHabits` + `KoaFeedback` trong ASCNDCore, chỉ lõi | `swift test` có test cho mọi luật ở §5 (kể cả thiếu dữ liệu → không nói) | — |
| 2 | `TodayKoaCard` + sheet "Vì sao?" + check-in sáng; gỡ chat, "Koa nhớ gì", TellKoa | simulator: đủ 5 trạng thái của mock, chế độ sáng / tối / chữ lớn; snapshot mới; ảnh trước / sau | ✔ (ảnh) |
| 3 | Học từ phản hồi (lớp 4) + trang "Koa biết gì về bạn" | test luật hạ ưu tiên; xoá một / xoá hết chạy trên simulator | — |
| 4 | (Tuỳ chọn) AI viết lại câu: một edge function mới nhận `facts` + `copyKey`, trả câu; app kiểm số khớp | bật / tắt bằng cờ; tắt thì vẫn đủ | ✔ (deploy) |

Mỗi giai đoạn một PR vào `native/ios-rewrite`, theo `AGENT_SESSION.md`. Cập nhật `CONSTRAINTS_AND_DEFERRED.md` ở mỗi PR.

## 9. Câu hỏi cho Kiệt
1. Check-in sáng có bắt buộc trước khi xem kế hoạch không? (Đề xuất: không.)
2. Đề xuất đổi buổi: chỉ đề xuất (đúng `PRODUCT_DECISION_V1`) hay cho tự đổi có hoàn tác? (Đề xuất: chỉ đề xuất.)
3. Bản đầu chỉ câu mẫu, hay bật AI viết câu ngay? (Đề xuất: câu mẫu; AI ở GĐ4.)
4. Dữ liệu `coach_memory` cũ trên server: giữ hay xoá?
5. Tối đa mấy điều mỗi ngày? (Đề xuất: 3.)
6. Thẻ có cần đổi cảnh Koa theo chủ đề (ngủ / ăn / tập, dùng ảnh `Day*Scene`) không? (Mock đang đổi.)

## 10. Rủi ro
- **Nói sai** khi dữ liệu thiếu hoặc lệch (Health không đồng bộ, ghi thiếu bữa). Giảm rủi ro: mỗi luật có điều kiện "đủ dữ liệu", và "Vì sao?" cho người dùng thấy số.
- **Phiền** nếu nói nhiều. Giảm rủi ro: tối đa 3 điều, học từ bỏ qua, nút "Đừng nhắc điều này".
- **Mất tính năng** người dùng cũ quen (chat). Hiện chưa có người dùng thật (`CONSTRAINTS_AND_DEFERRED.md` §2), nên đây là lúc rẻ nhất để đổi.
