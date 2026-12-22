# Koa: điểm yếu và đề xuất cải tiến (21/12/2026)

Kiệt yêu cầu: tìm điểm yếu của Koa so với những gì xảy ra quanh app, rồi đề xuất cải tiến.
**Trạng thái: Kiệt duyệt đợt 1 và 2 (21/12/2026, "Đợt 1 và 2"); đã làm trên nhánh `claude/koa-natural`. Đợt 3–5: Kiệt cho làm tự do trong đêm 22/12, không cần mock trước. Đã làm 3.1–3.5, 4.1–4.3, 4.5 (xoa đầu), 5.2, 5.4 (widget), 5.5, 5.6 trên nhánh `claude/koa-right-size`. 4.4, 5.1, 5.3 trên nhánh `claude/koa-new-things`.**

Cách soi: đọc code theo bốn góc (sự kiện, logic, phòng Koa, lời nói và hình ảnh), 229 trích dẫn đã đối chiếu
lại với code; chạy bản thử trên simulator iPhone 17 Pro Max. Mỗi mục ghi rõ mức chắc chắn:

- 👁 đã thấy trên simulator
- 📄 đúng theo code, chưa thấy trên máy

Đường dẫn tính từ `apps/ios/`; `Core/` = `Packages/ASCNDKit/Sources/ASCNDCore/`.

## Kết luận

Koa vẽ đẹp và diễn tốt. Chỗ yếu là **Koa không theo kịp những gì app đã biết**:

1. **Koa nói sai sự thật.** Vài câu và trạng thái không đúng với ngày của người dùng.
2. **Koa phản ứng sai cỡ.** Buổi thường, kỷ lục và lên hạng nhận cùng một phản ứng; có lúc phản ứng bị màn khác che.
3. **Koa không nhất quán.** Nhiều hình, nhiều cách xưng hô, nhiều cách hiểu "xong hết" và "tới giờ tập".
4. **Koa không nhớ gì về bạn.** Koa biết "đã tập", không biết tập bài gì, bao nhiêu ký.

## Đợt 1: Koa thôi nói sai (không cần hình mới)

| # | Đang xảy ra | Đề xuất | Nguồn |
|---|---|---|---|
| 1.1 👁 | Mở lại app sáng hôm sau (app chưa bị tắt hẳn): Koa, bốn thẻ trong ngày và widget vẫn là ngày hôm qua; thẻ kế hoạch thì đã sang ngày mới. | Phòng Koa đổi ngày cùng lúc với kế hoạch. Trong lúc tải thì mặt thường, không giữ mặt hôm qua. | `Core/Mascot/MascotRoom.swift:195`, `ASCND/Features/Today/TodayExtras.swift:453,776` |
| 1.2 📄 | Ngày nghỉ, ốm, tạm nghỉ: widget vẫn báo "Tới giờ tập!" từ 16 giờ, cạnh câu "Hôm nay mình nghỉ cùng bạn". | Kế hoạch bảo nghỉ thì bỏ tập khỏi "việc kế tiếp". | `Core/Today/MascotLine.swift:64`, `ASCND/Features/Today/TodayDayBlock.swift:145` |
| 1.3 👁 | Một câu mốc ("Kỷ lục mới. Koa thấy hết đó.") bám ở Hôm nay 1–3 ngày, đè lên cả lúc ngủ ít, ốm, tới giờ ngủ. Trong phòng, cùng kỷ lục được kể hai lần trong 30 giây. | Hiện một lần là xong. Không đè lên đêm, ốm, nghỉ, ngủ ít. Một chuyện chỉ kể một lần mỗi lượt. | `ASCND/Features/Progress/KoaJourneyView.swift:23`, `TodayDayBlock.swift:143` |
| 1.4 👁 | Đang tập dở 1/8 set, vào phòng Koa vẫn nghe "Tới giờ tập rồi! Mình khởi động xong rồi." Tập xong lúc mất mạng cũng vậy (📄). | Đang tập dở thì Koa nói buổi còn dở. Buổi vừa xong trên máy tính ngay, không chờ server. | `Core/Koa/KoaSchedule.swift:43`, `ASCND/Features/Mascot/MascotRoomView.swift:791` |
| 1.5 📄 | Xong "Tuần của Koa", tăng tạ theo gợi ý hay thử tính năng mới: Koa nói "Hôm nay đã vào chuỗi!". Chuỗi đã bỏ từ 02/11. | Mỗi loại thưởng một câu đúng việc. Xoá câu chuỗi. | `ASCND/Features/Mascot/KoaPeekHost.swift:141` |
| 1.6 📄 | Ngày làm tốt, không còn việc gì đang tới giờ: widget hiện "Mở ASCND để Koa thức dậy". | Widget luôn có câu cho ngày yên ổn; câu "thức dậy" chỉ dành cho dữ liệu cũ. | `TodayDayBlock.swift:214,433`, `ASCNDWidgets/KoaWidget.swift:151` |
| 1.7 📄 | Ốm, tạm nghỉ và ngày nghỉ theo lịch dùng chung câu "Hồi phục cũng là tập". Trong phòng, người ốm có thể nghe "Cơ bắp lớn lúc nghỉ đó". | Ba lý do, ba câu: ốm, tạm nghỉ (kèm ngày hẹn), nghỉ theo lịch. | `Core/Koa/KoaMood.swift:215` |
| 1.8 📄 | Đồ trong phòng hỏng theo số lần **ghi** nước, bữa, ngủ. Tập đủ 3/3 buổi mà không ghi nước, bữa, ngủ thì vẫn rơi vào bậc hỏng nhiều nhất (60 %/ngày). Đang tạm nghỉ cũng hỏng, và có thể bị nhờ "tập một buổi". | Tuần tập đủ lịch thì không hỏng. Chỉ tính thói quen người đó thật sự dùng, bỏ ngày tạm nghỉ và ốm. Koa tự sửa sau 2–3 ngày. | `Core/Koa/KoaBreakage.swift:56,72`, `ASCND/App/AppServices.swift:661` |
| 1.9 📄 | "Bạn về rồi! Mình nhớ bạn" nói với cả người mở app hằng ngày mà chỉ chưa tập. | Chỉ nói khi thật sự vắng app từ 3 ngày. | `Core/Koa/KoaTalk.swift:306`, `Core/Koa/KoaSchedule.swift:50` |
| 1.10 📄 | Đi bộ 15 phút từ Apple Health làm Koa hô "Pump! Buổi hôm nay đẹp lắm". | Đi bộ có câu riêng. "Pump" chỉ cho buổi tạ hoặc cardio. | `Core/Koa/KoaGains.swift:628` |

## Đợt 2: Koa và app cùng một ý

| # | Đang xảy ra | Đề xuất | Nguồn |
|---|---|---|---|
| 2.1 👁 | Koa bảo "Hôm nay nhẹ nhàng thôi nhé" ngay trên nút "Bắt đầu buổi tập" không đổi gì. Koa chỉ cần ngủ dưới 6 giờ; kế hoạch đòi ít nhất hai tín hiệu và đủ tin cậy mới đưa bản nhẹ. (Soi bằng cờ ép trạng thái, luật đọc trong code.) | Koa khuyên nhẹ thì dưới đó có nút "Bản nhẹ hơn". Người dùng vẫn tự chọn. | `Core/Today/DailyPlan.swift:89`, `Core/Koa/KoaMood.swift:218` |
| 2.2 👁 | Sắp ngủ, Koa nói "mình nghỉ sớm nhé" trên nút tập to nhất màn. Kế hoạch không biết giờ trong ngày. | Trong giờ cuối trước khi ngủ, đưa "Dời sang mai" lên cạnh nút tập. | `DailyPlan.swift:300` |
| 2.3 📄 | Có bốn cách hiểu "giờ tập". Giờ đặt trong lịch tuần chỉ dùng để xếp thẻ, Koa không biết. Người hay tập 21 giờ có thể bị báo "tới giờ tập" cả ngày, vì giờ tính ra vắt qua nửa đêm. | Một đồng hồ tập chung: lịch tuần, rồi giờ đã đặt, thói quen, mặc định 18 giờ. "Đợi tập" kéo dài khoảng 3 giờ rồi thôi. | `Core/Reminders/UserRhythm.swift:85`, `TodayExtras.swift:1258` |
| 2.4 👁 | "Xong hết" có ba định nghĩa. Uống 8/85 oz thì Hôm nay đếm là xong, phòng Koa thì chưa ("2/4 xong" và "Nhiệm vụ 1/5" cùng lúc). Ngày nghỉ làm đủ việc thì mặt ăn mừng không bao giờ hiện (📄). | Một luật chung cho chữ "xong hết"; ngày nghỉ có câu riêng "Nghỉ trọn vẹn rồi". | `Core/Koa/KoaMood.swift:207`, `Core/Mascot/MascotRules.swift:246`, `Core/Today/DayCheckIn.swift:46` |
| 2.5 📄 | Xong hết lúc 10 giờ sáng thì mắt sao tới 22 giờ rồi ngủ phụt, không có lúc buồn ngủ. Ngủ 5 giờ, tập xong từ 7 giờ, 9 rưỡi Koa lại khuyên nhẹ nhàng. | Ăn mừng khoảng một giờ rồi về mặt vui thường. Buồn ngủ luôn đến trước khi ngủ. Tập rồi thì thôi nói chuyện ngủ ít. | `KoaMood.swift:208–218` |

## Đợt 3: phản ứng đúng cỡ (cần mock trước)

| # | Đang xảy ra | Đề xuất | Nguồn |
|---|---|---|---|
| 3.1 👁 | Cảnh xong buổi giống hệt cho buổi thường và buổi có kỷ lục; theo code thì buổi đầu tiên, đủ tuần và lên hạng cũng vậy (📄). | Tiêu đề theo chuyện lớn nhất: lên hạng, buổi đầu, đủ tuần, kỷ lục, lên bậc, quay lại, buổi thường. Có tên bài và số thật. Buổi thường ngắn hơn. | `ASCND/App/WorkoutSummaryView.swift:84–104` |
| 3.2 👁 | Kỷ lục trong buổi tập chỉ là một nhãn chữ vàng; Koa vẫn thở dốc như mọi set. Ghi tay cùng kỷ lục đó thì lại có Koa cả màn hình (📄). Cảnh "KỶ LỤC MỚI!" đã có trong code nhưng còn hoãn từ 07/11. | Duyệt bản ngắn 1,5–2 giây mở đầu màn nghỉ, mỗi bài một lần mỗi buổi. | `ASCND/Features/Workout/KoaRestScreen.swift:259`, `Core/Koa/KoaPerformance.swift:391` |
| 3.3 👁 | Khi tập từ tab Performance, thẻ khen "Xong buổi tập. Koa tự hào về bạn!" (3,2 giây) chạy phía dưới cảnh xong buổi, không ai thấy: bấm kết thúc 23:39:38, máy ghi thẻ hiện 23:39:43, cảnh dài khoảng 8 giây. Thẻ lên hạng nằm cùng lớp nên có thể bị như vậy (📄). | Xếp hàng chờ màn trống. Chuyện đã kể ở tổng kết thì không kể lại. | `ASCND/App/RootTabView.swift:106,108` |
| 3.4 📄 | Lên hạng hiện thẻ "Huy chương mới!", không có Koa, dù tin là vóc dáng Koa đổi. Huy chương từ buổi tập đợi tới lần mở app sau. | Thẻ lên hạng riêng: Koa dáng cũ thành dáng mới. Xét huy chương ngay sau buổi. | `ASCND/Features/Mascot/CelebrationOverlay.swift:125` |
| 3.5 📄 | Ghi đêm ngủ 4 giờ ở Hôm nay: Koa bật mắt sao, rồi chuyển sang mệt. | Ba cỡ phản ứng: gật nhẹ, tự hào, mắt sao. Mắt sao chỉ cho cả ngày, cả tuần, kỷ lục. | `TodayDayBlock.swift:410`, `Core/Koa/KoaPeek.swift:49` |

## Đợt 4: Koa nhớ bạn

| # | Đang xảy ra | Đề xuất | Nguồn |
|---|---|---|---|
| 4.1 👁 | Vừa squat 82,5 kg, Koa nói "Bạn mạnh hơn hôm qua thật." Koa không biết tên bài, số ký, buổi trước hay buổi tới. | Đưa thêm cho Koa: buổi gần nhất, kỷ lục, số buổi tuần này, buổi kế. Ví dụ "Squat 82,5 kg! Hơn lần trước 2,5 ký." Thiếu số thì im. | `Core/Koa/KoaCompanion.swift:27` |
| 4.2 📄 | Lần ghé thứ hai trong ngày Koa thường im. Ngày nghỉ thì lặp cùng một câu mỗi lần. Hôm nay và widget chỉ có một câu cho mỗi trạng thái. | 4–5 câu cho trạng thái gặp hằng tuần, không lặp câu vừa nói. Bộ xoay câu có sẵn ở thông báo. | `KoaTalk.swift:300,323`, `ASCND/Features/Mascot/KoaDirectorDriver.swift:395` |
| 4.3 📄 | Mắt và lời không nối nhau: Koa có thể nói với bạn khi đang nhìn chậu cây, ngắm bảng rồi đi về không nói gì. | Nhìn người xem trước khi nói. Đang ở bảng, kệ hay cửa sổ thì nói về đúng thứ đó. | `KoaDirectorDriver.swift:341,378` |
| 4.4 📄 | Mua đồ, đủ bộ, có cúp mới: Koa không phản ứng. Cúp chạm được nhưng không ai mách. | Lần ghé đầu sau đó Koa nhìn món mới và nói một câu, mỗi món một lần, không gợi ý mua. | `ASCND/Features/Mascot/ShopView.swift:804`, `MascotRoomView.swift:541` |
| 4.5 📄 | Xoa đầu Koa không được nhận ra, dù Koa có câu "Xoa nữa đi mà". Đèn đung đưa trên đầu mà Koa không nhìn. | Nhận cử chỉ xoa chậm; Koa liếc theo đèn và cây. | `Core/Koa/KoaDirector.swift:235,360` |

## Đợt 5: một Koa duy nhất

| # | Đang xảy ra | Đề xuất | Nguồn |
|---|---|---|---|
| 5.1 👁 | Hôm nay có hai Koa khác nhau cùng lúc: Koa thật (đội mũ bạn mua) và Koa vẽ sẵn trong bốn thẻ (không đồ, không theo hạng). Trang nâng cấp có Koa thứ ba. Ngày nghỉ, thẻ tập vẫn vẽ Koa nâng tạ (📄). | Trước mắt: ngày nghỉ đổi ảnh. Sau đó mock thẻ dùng chính Koa của người dùng trên nền vẽ cũ. **Cần mock.** | `ASCND/Features/Today/TodayDayCard.swift:117,269` |
| 5.2 📄 | Koa xưng mình, tớ, Koa; gọi bạn, cậu. Có khi lẫn trong một lượt ghé. "Phòng linh vật" và "phòng Koa" cùng tồn tại (👁). | Chốt một cặp xưng hô và một tên phòng, sửa một lượt, có test giữ. | bảng dịch `koa.*`, `mr.*` |
| 5.3 👁 | Performance và phần đầu Tiến bộ không có Koa, dù lời hứa sản phẩm là thấy tiến bộ của mình qua Koa. | Một chỗ nhỏ ở Tiến bộ: Koa hiện tại, còn bao nhiêu tới bậc sau. Performance để yên cho việc tập. **Cần mock.** | `PRODUCT_DECISION_V1.md` |
| 5.4 📄 | Chạm Koa mỗi nơi một kiểu: ở Hôm nay mở phòng, ở widget mở Hôm nay, ở thẻ ló lên thì chỉ đóng. Koa nói "Xem lại trong Hành trình" nhưng chạm lại vào phòng. | Chạm Koa là tới Koa, hoặc tới đúng thứ Koa đang nói. | `ASCNDWidgets/KoaWidget.swift:53` |
| 5.5 📄 | Koa hỏng đồ, nhờ ghi bữa, nhưng thẻ không có nút ghi. | Thêm nút ghi ngay trên thẻ, xong thì cảnh sửa chạy. | `MascotRoomView.swift:687` |
| 5.6 📄 | VoiceOver đọc "Koa, cấp 7" (cấp XP đã bỏ), không đọc lời Koa. Giảm chuyển động thì chạm Koa không đổi mặt. | Đọc hạng, tâm trạng, lời nói. Giảm chuyển động vẫn đổi nét mặt. | `MascotRoomView.swift:1666–1667` |

## Giữ nguyên, đừng làm lại

- Một bộ tính cảm xúc chung cho Hôm nay, widget và phòng (`KoaMood.resolve`); sửa ở một chỗ là cả ba đổi.
- Mặt khác thường luôn có câu giải thích.
- Koa không trách, không nhắc chuỗi, không phản ứng với calo hay thứ chưa ghi.
- Màn nghỉ giữa set dùng số thật; cúp và khung mốc đến từ buổi tập thật.
- Trang phục và vóc dáng theo hạng có mặt ở mọi chỗ vẽ Koa bằng hình vector.

## Cần Kiệt quyết

1. **Xưng hô:** đề xuất "mình / bạn" (ít phải sửa, hợp giọng hiện tại).
2. **Đi bộ:** có tính là xong nhiệm vụ tập và trả xu không? Đề xuất không, chỉ khen.
3. **Cảnh kỷ lục:** duyệt bản ngắn không?
4. **Đồ hỏng:** đồng ý "tuần tập đủ lịch thì không hỏng" không? Luật cũ Kiệt duyệt 06–07/11.

Câu 2 và 4 thuộc đợt 1 (mục 1.10 và 1.8). Nếu Kiệt không nói khác thì làm theo đề xuất. Câu 1 cần trước đợt 4, câu 3 cần trước đợt 3.

## Chưa kiểm

- Widget thật ngoài màn hình chính, VoiceOver bằng tai, iPhone thật.
- Thẻ lên hạng bị che, tập xong khi mất mạng, buổi đi bộ từ Apple Health: mới đọc code.
- Tỉ lệ đồ hỏng là phép tính từ luật, không phải số đo.
