# Phòng thí nghiệm ASCND · Báo cáo số 2 — "Sau app thể dục là gì?"


> **Trạng thái 04/12/2026:** hướng "Personal Evidence Engine" được thu hẹp bởi
> [`EVIDENCE_BASED_PLANNING.md`](../EVIDENCE_BASED_PLANNING.md): thí nghiệm có chủ đích (E1) tạm ẩn lời mời cho tới
> khi sửa thống kê (mẫu số, ngày thiếu, ITT); E2 / E3 hoãn; dữ liệu đúng đi trước mọi trí tuệ. Báo cáo giữ nguyên làm lịch sử.

Ngày: 30/11/2026. Theo chỉ thị "GODMODE — Operational Intelligence Awakening", nhiệm vụ 1 (Kiệt, chat 30/11).
Phạm vi: **chỉ nghiên cứu**, không sửa code sản phẩm. Đi tiếp từ [`LAB_REPORT_01.md`](LAB_REPORT_01.md) và
[`ENGAGEMENT_RESEARCH.md`](ENGAGEMENT_RESEARCH.md), không lặp lại.

**Nhãn bằng chứng** (như báo cáo 1): **[Đo được]** số liệu do nguồn gốc công bố · **[Nghiên cứu]** bài bình duyệt ·
**[Tài liệu]** tài liệu chính thức mô tả tính năng · **[Tuyên bố]** công ty / báo chí nói, chưa kiểm chứng ·
**[Giả thuyết]** suy luận của báo cáo này, chưa ai kiểm. Mọi đoạn "năm 2030 / 2040" là **suy đoán**, không phải tri thức về tương lai.

---

## 0. Kết luận trước (đọc 1 phút)

1. **Cái đến sau app thể dục không phải app rộng hơn, mà là app *biết cái gì hiệu quả với riêng bạn*.**
   Mọi đối thủ lớn đã có: theo dõi (Apple, Garmin), điểm hồi phục (WHOOP, Oura), chatbot đọc dữ liệu (WHOOP Coach,
   Oura Advisor, Fitbit Gemini), cộng đồng (Strava). Chưa ai bán được **câu trả lời có bằng chứng cho câu hỏi "với
   *tôi*, làm gì thì có tác dụng?"**, và chưa ai thiết kế sản phẩm quanh **việc bỏ cuộc** (khoảng 92–97 % người dùng
   app thể dục rời đi trong 30 ngày [Đo được, nhiều nguồn benchmark — §4.5]).
2. **Đề xuất định danh: ASCND = "Personal Evidence Engine" có Koa làm giao diện.** Một hệ thống chạy các thí nghiệm
   nhỏ trên chính người dùng (thói quen, lịch, cách nhắc), ghi lại cái gì *thật sự* đổi kết quả của họ, rồi điều chỉnh
   kế hoạch. Koa là cách hệ thống ấy nói chuyện, không phải đồ trang trí. Đây là **đào sâu hướng A**, không phải bỏ nó.
3. **Ba cơ hội có thể tạo hạng mục mới** (chi tiết §7):
   (a) **Sổ "Cái gì hiệu quả với tôi"** — tài sản dữ liệu tích luỹ theo năm, không đối thủ nào sao chép được vì nó là
   của từng người; (b) **Dự đoán trước, chấm điểm sau** — Koa dự đoán ngày mai và công khai độ chính xác, biến niềm tin
   thành thứ đo được; (c) **Động cơ quay lại** — sản phẩm được thiết kế cho người *đã bỏ*, không chỉ người đang tập.
4. **Chỗ tôi phản đối hiện trạng (§8):** phần Cộng đồng (~10,5 nghìn dòng UI) là nợ, không phải tài sản; "Phòng thí
   nghiệm của Koa" vừa làm (#1047/#1051) **không mới** — WHOOP Journal đã làm đúng ngưỡng "5 có / 5 không" từ trước
   [Tài liệu]; và câu hỏi lớn nhất của ASCND không phải "tính năng nào" mà là **"làm sao có 20 người dùng thật để đo"**.
5. **Bước kế tiếp đề xuất:** 3 thí nghiệm cấp 1 (1–3 ngày) ở §9, cả ba không cần server mới, không cần tiền.

---

## 1. Đánh giá thẳng: ASCND hôm nay là gì?

### 1.1 Số đo (repo `native/ios-rewrite` @ `d77ea02`, 30/11)

| Hạng mục | Số | Nhận xét |
|---|---|---|
| Tệp Swift trong app (`ASCND/`) | 223 tệp, ~73 nghìn dòng | Rộng: 15 khu tính năng |
| Tệp Swift trong lõi (`ASCNDKit/Sources`) | 288 tệp | Lõi thuần, test trên Linux: điểm mạnh thật |
| Test lõi | ~2.600 test | Có test thuộc tính + đột biến ngược: hiếm thấy ở app 0 người dùng |
| Khu Cộng đồng | ~10,5 nghìn dòng UI | **Đang đóng băng** (Kiệt 29/11) |
| Khu Koa / Mascot | ~9,6 nghìn dòng UI | Trọng tâm cảm xúc |
| Chuỗi dịch | 3.536 khoá × 3 ngôn ngữ | Chi phí bảo trì lớn cho mỗi tính năng mới |
| Edge function AI | 7 (`ai-coach`, `ai-log-parse`, `ai-weekly-review`…) | Chưa xác nhận chạy đầu cuối (V1 GĐ0) |
| Người dùng thật | **0** | Phát hành bị chặn (đầu tư, Apple Developer) |

### 1.2 Định danh thật (không phải định danh mong muốn)

**ASCND hiện là một trình lập lịch tập theo luật, được dựng rất cẩn thận, có một linh vật dễ thương, và kéo theo phần
lớn tính năng của một app thể dục tổng hợp (dinh dưỡng, nước, cơ thể, huy chương, cộng đồng) từ bản React Native cũ.**

- **Điểm mạnh thật:** Daily Plan Engine minh bạch (luật + lý do + phương án), Gains không trừng phạt nghỉ, kỷ luật kỹ
  thuật (lõi thuần, property test). Đây là nền tốt cho một "evidence engine" — vì muốn chạy thí nghiệm trên người thì
  luật phải tất định và test được.
- **Điểm yếu thật:** câu "Koa hiểu lịch tập của tôi" chưa có cơ chế *học*. Mọi luật hiện là luật chung, viết tay,
  giống nhau cho mọi người. App *phản ứng* (lỡ buổi → bù), chưa *học* (với người này, nhắc lúc 7 giờ hay 18 giờ thì
  họ tập?).
- **So với thị trường:** mọi thứ ASCND có, một đối thủ lớn đã có bản tốt hơn hoặc bằng — trừ ba thứ: (i) không trừng
  phạt nghỉ một cách có hệ thống, (ii) luật minh bạch kèm lý do, (iii) Koa như một nhân vật có trạng thái. Đó là ba hạt
  giống của khác biệt, cả ba đều nhỏ.

### 1.3 Trả lời 6 câu hỏi "nhà khoa học 2040" (suy đoán có căn cứ)

| Câu hỏi | Điều đã có bằng chứng | Suy đoán (đánh dấu rõ) |
|---|---|---|
| Trợ lý AI cá nhân năm 2030? | LLM sức khoẻ đã ngang chuyên gia trên đề thi: PH-LLM 88 % câu hỏi thể lực vs chuyên gia 71 % [Nghiên cứu, Nature Medicine 2025]. Mô hình trên máy miễn phí cho dev từ iOS 26 [Tài liệu, Apple]. | [Giả thuyết] Năng lực trả lời trở thành hàng hoá; khác biệt chuyển sang **trí nhớ dài hạn + quyền hành động + độ tin cậy đo được**. |
| AI hiểu hành vi qua *năm* thay vì *cuộc trò chuyện*? | Oura Advisor đã lưu "Memories" có thể xoá [Tài liệu]. Nghiên cứu 2026 về agent sức khoẻ có trí nhớ phân tầng, chạy cục bộ (HiMe, HealthClaw) [Nghiên cứu, preprint]. | [Giả thuyết] Giá trị nằm ở **chuỗi nhân quả cá nhân** (cái gì gây ra cái gì *ở người này*), không ở khối lượng dữ liệu. |
| Khi tập, ngủ, ăn, động lực nối với nhau? | WHOOP nối xét nghiệm máu với dữ liệu 24/7 và coach [Tài liệu, 09/2025]. WHOOP Journal tính tương quan hành vi ↔ hồi phục [Tài liệu]. | [Giả thuyết] Tương quan đã thành mặc định; **can thiệp có kiểm soát** (thử A/B trên chính mình) là bước tiếp theo chưa ai làm đại trà. |
| Cách đo phát triển con người mới? | Thời gian hình thành thói quen: trung vị 59–66 ngày, dao động 4–335 ngày [Nghiên cứu, Singh 2024]. | [Giả thuyết] Đơn vị đo nên là **"khả năng quay lại"** và **"độ ổn định"**, không phải "chuỗi ngày". |
| Bạn đồng hành số như giao diện chuyển hoá dài hạn? | Thú ảo trong app cai thuốc tăng gắn bó ~20 % nhưng chưa thấy khác biệt về kết quả bỏ thuốc [Nghiên cứu, JMIR]. | [Giả thuyết] Linh vật kéo được *gắn bó*, chưa chứng minh kéo được *kết quả*. Koa phải gắn với cơ chế học, không đứng một mình. |
| Đột phá kỹ thuật nào đổi cách ASCND chạy? | LLM trên máy; ước lượng tư thế bằng camera điện thoại đếm lần lặp được, nhưng độ chính xác phụ thuộc mạnh vào góc đặt máy [Nghiên cứu, JMIR mHealth 2026]; CGM không kê đơn [Tài liệu, FDA 2024]. | Xem §5. |

---

## 2. Đối thủ và ngành lân cận: rút nguyên lý, không chép tính năng

| Sản phẩm | Điều quan sát được | Nguyên lý rút ra | Áp vào ASCND thế nào (giả thuyết) |
|---|---|---|---|
| **WHOOP** | Journal ghi 140–300+ hành vi; phân tích mở khi có ≥ 5 "có" và ≥ 5 "không" trong 90 ngày; khuyên theo dõi < 10 hành vi; tự nói rõ là tương quan [Tài liệu]. Advanced Labs nối xét nghiệm máu + coach [Tài liệu]. | **Tự quan sát có cấu trúc** tạo giá trị mà chatbot không tạo được. | Koa Lab của ASCND đang ở *đúng* mức này → phải đi tiếp tới **can thiệp có kiểm soát** (§7a), nếu không thì chỉ là bản sao. |
| **Oura** | Advisor lưu "Memories", người dùng xoá được, chọn giọng, chỉnh tần suất check-in hoặc tắt hẳn [Tài liệu]. | **Trí nhớ minh bạch + quyền tắt** là điều kiện để AI được phép "biết nhiều". | Mọi điều Koa "nhớ" phải hiện được, sửa được, xoá được. |
| **Garmin** | Connect+ (03/2025) bị chê: "Active Intelligence" là "helpful math", ví dụ "càng về chiều càng mệt" [Tuyên bố, TechRadar]. | **Nhận định hiển nhiên phá niềm tin nhanh hơn không có nhận định.** | Luật "không có thì không hiện" (mock bản 2) là đúng; cần thêm bộ lọc "hiển nhiên" (§3 #14). |
| **Duolingo** | 52,7 triệu DAU Q4/2025, +30 %; ưu tiên tăng người dùng hơn doanh thu năm 2026, chấp nhận mất >50 triệu USD bookings; >10 triệu người giữ streak ≥ 1 năm; 1/3 DAU có Friend Streak [Đo được, thư cổ đông]. | **Đo một chỉ số giữ chân (CURR) và tối ưu điên cuồng quanh nó.** Bạn bè là cơ chế giữ chân, không phải mạng xã hội. | ASCND cần **một** chỉ số bắc cầu (§9 "Tỷ lệ quay lại trong 7 ngày sau lần lỡ đầu"). "Bạn tập 2 người" > bảng tin. |
| **Spotify Wrapped** | 2025: >200 triệu người tương tác trong 24 giờ (+19 %), >500 triệu lượt chia sẻ ngày đầu (+41 %) [Tuyên bố, số của Spotify]. | **Kể lại dữ liệu của chính mình như một câu chuyện có bản sắc** ("tuổi nghe nhạc của bạn") lan truyền mạnh hơn mọi biểu đồ. | "Hồ sơ huấn luyện" theo mùa, nói *bạn là kiểu người tập nào* — không phải tổng số buổi. |
| **Strava** | 1 triệu câu lạc bộ (gần ×4 trong 2025); 46 % người khảo sát muốn dùng AI như coach [Tuyên bố]. Nhà phê bình: ngành vẫn chưa biết AI giúp gì hơn là tóm tắt buổi tập [Tuyên bố, T3]. | **Nhóm nhỏ thật > mạng xã hội lớn.** | Hoãn bảng tin; nếu làm xã hội thì làm nhóm 2–5 người. |
| **Google PH-LLM / Fitbit** | Gemini tinh chỉnh cho ngủ / thể lực; ngang chuyên gia trên 857 ca; mẫu lệch về người năng động [Nghiên cứu]. | **Năng lực diễn giải dữ liệu sắp là hàng hoá.** | Đừng cạnh tranh ở "AI giải thích hay hơn". Cạnh tranh ở "AI *kiểm chứng* được cho bạn". |
| **Fintech cam kết (stickK, thí nghiệm Stockholm)** | Hợp đồng cam kết có tiền phạt tăng 21 % lượt tới gym; bản không tiền +8 % (không có ý nghĩa thống kê, p = 0,085) [Nghiên cứu]. Hiệu quả dài hạn sau khi hết hợp đồng yếu [Nghiên cứu, Royer và cộng sự]. | **Cam kết có giá thì có tác dụng, nhưng không tạo thói quen tự thân.** | Cam kết bằng *xu của Koa* (đã có) là bản "giá thấp" đáng thử; không dùng tiền thật. |
| **Lái xe tự hành ("chạy bóng")** | Khái niệm: hệ thống dự đoán âm thầm song song với con người, so với thực tế, chỉ lên tiếng khi đã đủ đúng. | **Xây niềm tin bằng dự đoán được chấm điểm, trước khi được phép hành động.** | Koa chạy "chế độ bóng" (§3 #2) trước khi được tự đổi kế hoạch. |

**Kết hợp năm ngành thành một trải nghiệm:**

```
Duolingo (một chỉ số giữ chân + quay lại không phạt)
  + WHOOP (tự quan sát có cấu trúc)
  + phương pháp thử nghiệm lâm sàng N-of-1 (can thiệp có kiểm soát)
  + lái tự hành (chạy bóng, chấm điểm dự đoán)
  + Spotify Wrapped (kể chuyện bản sắc từ dữ liệu)
= "Koa thử cho bạn, đoán trước cho bạn, và kể lại bạn là ai — kèm bằng chứng"
```

---

## 3. Ba mươi hai ý tưởng (không phải 30 biến thể chatbot)

Mỗi dòng: **ý tưởng** — cái gì khiến nó khác — nền tảng. Đánh số để tham chiếu từ roadmap.

### A. Học từ chính người dùng (khoa học về cá nhân)
1. **Thí nghiệm 2 tuần một chạm** — Koa đề xuất *một* thay đổi (giờ tập, độ dài buổi, ngủ sớm), tự xen kẽ ngày A/B, tự
   kết luận. *Khác:* WHOOP chỉ tương quan; đây là can thiệp ngẫu nhiên hoá trên một người. Nền: thử nghiệm N-of-1 —
   công cụ có (StudyMe, StudyU) nhưng tổng quan nói bằng chứng cải thiện kết quả còn mỏng, ứng dụng tự theo dõi hầu như
   không hỗ trợ phân tích [Nghiên cứu].
2. **Chế độ bóng của Koa** — Koa dự đoán âm thầm "mai bạn có tập không / tập được bao nhiêu" 30 ngày, chỉ khi độ chính
   xác vượt ngưỡng mới được đề xuất đổi kế hoạch. *Khác:* AI phải *kiếm* quyền hành động bằng thành tích đo được.
3. **Bảng điểm hiệu chỉnh công khai** — "Koa đoán đúng 78 % ngày tập của bạn tháng này." *Khác:* chưa app sức khoẻ nào
   công bố độ chính xác của chính nó cho người dùng.
4. **Bộ chọn lời nhắc học được (bandit)** — mỗi người một chiến lược nhắc (giờ, giọng, có/không) học bằng Thompson
   sampling. Nền: HeartSteps — gợi ý theo ngữ cảnh tăng ~66 % bước trong 30 phút lúc đầu, rồi hiệu ứng nhạt dần
   [Nghiên cứu, MRT 44 người]. *Khác:* hệ thống phải học cả *sự nhạt dần*, không chỉ giờ tốt nhất.
5. **Sổ "Cái gì hiệu quả với tôi"** — mọi thí nghiệm (#1) ghi thành một dòng có hạng bằng chứng (đã thử / gợi ý /
   chắc chắn). Mang theo được qua năm, qua thiết bị. *Khác:* tài sản tích luỹ, không phải bảng điều khiển.
6. **Thẻ "đi kèm vs gây ra"** — mỗi phát hiện ghi rõ đang ở bậc nào (tương quan → thử nghiệm → lặp lại).
   *Khác:* dạy người dùng tư duy bằng chứng như một phần trải nghiệm.
7. **Ngân sách thay đổi** — Koa không bao giờ đề xuất quá một thay đổi cùng lúc (để biết cái gì có tác dụng).
   *Khác:* chống lại xu hướng app "khuyên 10 thứ một lúc".

### B. Thời gian và dự đoán
8. **Máy mô phỏng tuần** — trước khi lưu lịch mới, xem "tuần này nếu theo lịch A vs B" dựa trên lịch sử *của bạn*
   (tỷ lệ hoàn thành theo thứ, giờ). *Khác:* lịch được thử trước khi sống. (Mở rộng `GainsProjection` sang tỷ lệ
   hoàn thành thật.)
9. **Dự báo rủi ro bỏ cuộc** — từ nhịp mở app, lỡ buổi, giờ ghi: xác suất bỏ 14 ngày tới. Dùng nội bộ để đổi giọng
   Koa (bớt yêu cầu, nhiều chọn lựa nhỏ). *Khác:* app tự "giảm tải" khi bạn đang trượt, thay vì nhắc dồn.
10. **"Phiên bản bạn năm sau"** — Koa đóng vai bạn sau 12 tháng giữ nhịp, trả lời bằng số thật từ mô phỏng. Nền:
    gặp "bản thân tương lai" tăng tiết kiệm hưu [Nghiên cứu, Hershfield 2011]; bản chat với "Future You" giảm lo âu
    [Nghiên cứu, preprint 2024]. Bằng chứng cho *tập luyện* còn mỏng — cần kiểm. *Khác:* bản thân tương lai được neo
    bằng dữ liệu, không bằng ảnh già hoá.
11. **Lịch theo mùa sống** — app nhận ra "mùa" (thi cử, Tết, công tác) từ mẫu hành vi và đề xuất "chế độ mùa" (giữ
    tối thiểu) thay vì để bạn tự rơi. *Khác:* kế hoạch có chu kỳ cuộc sống, không chỉ chu kỳ tập.
12. **Mốc khởi đầu mới cá nhân** — ngoài thứ Hai / mùng 1 (đã làm #1044): sinh nhật, sau chuyến đi, ngày lương.
    Nền: fresh-start effect [Nghiên cứu, Dai và cộng sự 2014].

### C. Giao diện thích ứng
13. **Today một câu** — trên cùng chỉ một câu do engine chọn; phần còn lại lộ dần theo mức gắn bó. Người mới thấy 3
    thứ; người 6 tháng thấy 12. *Khác:* độ phức tạp tăng theo năng lực, như game mở khoá dần.
14. **Bộ lọc "hiển nhiên"** — mọi nhận định qua một kiểm tra: người dùng có tự biết điều này không? (vd "bạn ngủ ít
    hơn khi ngủ muộn") → không hiện. *Khác:* trực tiếp chữa bệnh "helpful math" của Garmin.
15. **Giao diện theo trạng thái năng lượng** — ngày phục hồi thấp: chữ to hơn, ít lựa chọn, một nút. *Khác:* UI biết
    bạn mệt, không chỉ biết bạn có lịch.
16. **Ghi bằng một câu nói ở mọi nơi** — "đẩy ngực 3x8 60kg rồi ăn phở" → hai bản ghi. Đã có `ai-log-parse`; khác
    biệt là đưa nó thành *đường chính*, không phải màn phụ. Mô hình trên máy làm được bản offline [Tài liệu, Apple FM].

### D. Thị giác máy tính và cảm biến
17. **Camera đếm lần lặp + nhịp** — đặt máy, tập, app đếm và ghi. Nền: đếm được nhưng chính xác nhất ở góc chéo /
    trước mặt, cách 1,8–2 m [Nghiên cứu, JMIR mHealth 2026, 44 người, bài không tạ]. *Khác:* bỏ thao tác ghi tay —
    rào cản lớn nhất của app tạ.
18. **Ảnh tiến bộ có chuẩn hoá** — app hướng dẫn cùng góc / ánh sáng, so bằng đường viền chứ không bằng số đo cơ thể.
    *Khác:* tiến bộ hình thể mà không ép cân nặng.
19. **Phát hiện "buổi tập xấu" từ tốc độ thanh tạ** — tốc độ lặp chậm dần qua các buổi = mệt tích luỹ. Nền: huấn luyện
    theo vận tốc (VBT) đã có trong thể thao [Giả thuyết cho điện thoại; cần kiểm độ chính xác].
20. **Glucose như tín hiệu bữa trước tập** — người dùng có CGM không kê đơn (Stelo, Lingo) [Tài liệu, FDA 2024]: thí
    nghiệm "ăn gì trước buổi chiều thì buổi tập tốt hơn". *Khác:* nối dinh dưỡng với *buổi tập*, không với cân nặng.

### E. Tâm lý xã hội (không phải mạng xã hội)
21. **Bạn đồng hành 2 người** — ghép hai người cùng nhịp; chỉ thấy "bạn ấy đã tập hôm nay", không bảng tin.
    Nền: 1/3 DAU Duolingo có Friend Streak [Đo được].
22. **Lời hứa với một người thật** — trước tuần mới, gửi một lời hứa ngắn cho một người bạn chọn; Koa báo kết quả cuối
    tuần cho cả hai. Nền: cam kết có giá trị xã hội [Giả thuyết; cam kết có tiền có bằng chứng — §2].
23. **Cam kết bằng xu của Koa** — đặt cược xu cho tuần; đạt thì Koa mua đồ, không đạt thì xu vào "quỹ quay lại" (không
    mất). *Khác:* cam kết có giá mà không phạt tiền thật, không phá luật "không trừng phạt nghỉ".
24. **Câu chuyện mùa (kiểu Wrapped)** — mỗi quý: "bạn là kiểu người tập *buổi sáng kiên trì*" + 3 phát hiện của sổ
    bằng chứng. Lan truyền được. Nền: Wrapped 500 triệu lượt chia sẻ ngày đầu [Tuyên bố].

### F. Bản sắc số
25. **Hồ sơ năng lực thay vì hạng** — Gains hiện là thang trừu tượng; hồ sơ năng lực nói *làm được gì* (đẩy 1,0× cân
    nặng, chạy 5 km không nghỉ, quay lại sau 3 lần bỏ). *Khác:* bản sắc gắn với năng lực thật, không với điểm.
26. **Huy chương "quay lại"** — thành tích cao nhất là quay lại sau lần bỏ dài nhất. *Khác:* ăn mừng thứ mà mọi app
    khác lờ đi.
27. **Koa lớn theo *cách* bạn tập, không theo *lượng*** — người tập đều thì Koa bền bỉ; người hay quay lại thì Koa
    kiên cường. *Khác:* nhân vật phản chiếu tính cách, không phải thanh tiến trình.

### G. Tác tử (agent)
28. **Koa thương lượng với lịch làm việc** — đọc lịch (EventKit, có quyền), tìm khe, *đề xuất* giờ tập tuần sau, tự
    dời khi họp đè. *Khác:* kế hoạch tập sống cùng lịch thật, không song song.
29. **Tác tử "trước chuyến đi"** — phát hiện chuyến đi trong lịch, soạn sẵn buổi tập khách sạn 20 phút không dụng cụ.
30. **Bản tóm tắt cho huấn luyện viên / bác sĩ** — một nút xuất 30 ngày thành một trang người thật đọc được.
    *Khác:* ASCND làm cầu nối với người chuyên môn, không thay họ.

### H. Ý tưởng "nghe vô lý", giữ lại cơ chế
31. **Koa có thể *chết* — nhưng chỉ khi bạn xoá app** — mọi trạng thái khác đều hồi phục được. *Cơ chế giữ lại:*
    thông báo rõ "không bao giờ mất gì vì nghỉ" làm *điểm bán hàng* — đối lập với nỗi sợ mất streak.
32. **App tự đề nghị bạn dùng nó ít hơn** — khi một thói quen đã tự động (thời gian hình thành trung vị 59–66 ngày
    [Nghiên cứu]), Koa đề xuất "bạn không cần nhắc nữa" và lùi về. *Cơ chế:* đo thành công bằng *độc lập*, xây niềm
    tin dài hạn; mâu thuẫn thẳng với tối ưu DAU — đó là lý do nó khác biệt.

---

## 4. Mười hướng trả lời "Bỏ hết giả định về app thể dục thì xây gì?"

| # | Hướng | Một câu | Đánh giá nhanh |
|---|---|---|---|
| 1 | **Personal Evidence Engine** | Hệ thống chạy thí nghiệm trên chính bạn, giữ sổ "cái gì hiệu quả" | Khác biệt cao, kiểm được sớm, khó sao chép theo thời gian |
| 2 | **Return Engine** | Sản phẩm cho người đã bỏ: phát hiện trượt sớm, quay lại không xấu hổ | Đánh thẳng vào con số 92–97 % rời đi; thị trường lớn nhất là người đã bỏ |
| 3 | **Trust-scored companion** | Koa chỉ được hành động khi dự đoán đã được chấm điểm đủ tốt | Niềm tin thành đại lượng đo được |
| 4 | Hệ điều hành năng lực cá nhân | Hồ sơ năng lực di động (chứng nhận "làm được gì") | Cần hệ sinh thái bên ngoài công nhận; xa |
| 5 | Lớp trung gian giữa người và dữ liệu sức khoẻ | Một agent đọc mọi nguồn (Health, CGM, lịch), trả lời và hành động | Đối thủ (Apple, Google) có lợi thế nền tảng; cạnh tranh trực diện là thua |
| 6 | Bạn đồng hành tiến hoá | Koa thành nhân vật lâu dài, tính cách phản chiếu bạn | Gắn bó cao, bằng chứng kết quả yếu [Nghiên cứu, thú ảo] |
| 7 | Mô phỏng đời sống | "Sim" các lựa chọn lối sống trước khi sống | Hấp dẫn, nhưng mô hình sai thì phản tác dụng |
| 8 | Huấn luyện vi mô theo ngữ cảnh | Can thiệp đúng lúc (JITAI) thay cho kế hoạch tuần | Hiệu ứng nhạt dần theo thời gian [Nghiên cứu, HeartSteps] |
| 9 | Hợp đồng cam kết xã hội | Cam kết có người chứng, có giá | Hiệu quả trong hợp đồng, yếu sau đó [Nghiên cứu] |
| 10 | App biết rút lui | Đo thành công bằng việc bạn không cần app | Mô hình kinh doanh khó; nhưng làm *tính năng* (#32) thì được |

**Ba hướng có tiềm năng tạo hạng mục mới nhất** (chọn theo: giá trị biến đổi, khác biệt, cơ hội kỹ thuật, khả năng
phòng thủ dài hạn, có đường kiểm chứng thực tế): **#1 Evidence Engine, #2 Return Engine, #3 Trust-scored companion.**
Chúng không phải ba sản phẩm — chúng là **ba tầng của một sản phẩm**:

```mermaid
flowchart LR
  subgraph Return["Return Engine — giữ người ở lại đủ lâu"]
    R1[Phát hiện trượt sớm] --> R2[Giảm yêu cầu, quay lại không phạt]
  end
  subgraph Evidence["Evidence Engine — học cái gì hiệu quả"]
    E1[Đề xuất 1 thay đổi] --> E2[Xen kẽ A/B 2 tuần] --> E3[Kết luận + hạng bằng chứng] --> E4[(Sổ 'Cái gì hiệu quả với tôi')]
  end
  subgraph Trust["Trust layer — Koa kiếm quyền hành động"]
    T1[Dự đoán âm thầm] --> T2[Chấm điểm công khai] --> T3{Đủ chính xác?}
    T3 -- có --> T4[Được đề xuất đổi kế hoạch]
    T3 -- chưa --> T1
  end
  Return --> Evidence
  E4 --> T1
  T4 --> Daily[Daily Plan Engine hiện có]
  Daily --> Koa((Koa nói ra))
```

Vì sao khó sao chép: đối thủ chép được *tính năng* trong một quý, nhưng **sổ bằng chứng của một người sau 2 năm** thì
không chép được — người dùng mất nó nếu rời đi. Đó là lợi thế chuyển đổi (switching cost) *có lợi cho người dùng*,
khác với lock-in bằng streak.

---

## 5. Năm công nghệ nên điều tra

| Công nghệ | Trạng thái (bằng chứng) | Vì sao với ASCND | Rủi ro |
|---|---|---|---|
| **Apple Foundation Models** (LLM trên máy) | Có từ iOS 26, offline, riêng tư, suy luận miễn phí [Tài liệu, Apple 09/2025] | Ghi bằng câu nói, diễn giải phát hiện, **không tốn server, không gửi dữ liệu sức khoẻ đi** — khớp ràng buộc "chưa có đầu tư" | Mô hình nhỏ: sai số học, cần kiểm từng tác vụ; chỉ máy hỗ trợ Apple Intelligence |
| **Thiết kế thí nghiệm N-of-1 + phân tích Bayes** | Có nền tảng nghiên cứu (StudyMe, StudyU); bằng chứng cải thiện kết quả còn mỏng [Nghiên cứu] | Lõi của Evidence Engine; chạy được thuần Swift, test trên Linux | Người dùng không tuân thủ lịch A/B; cỡ mẫu nhỏ |
| **Contextual bandit / micro-randomized trial** | HeartSteps: hiệu ứng có nhưng nhạt dần [Nghiên cứu] | Học chiến lược nhắc theo người; đo được hiệu ứng thật | Cần nhiều người dùng để chọn chính sách tốt; 0 người dùng hiện tại |
| **Ước lượng tư thế trên máy** (Vision / MediaPipe) | Đếm được; độ chính xác phụ thuộc góc máy [Nghiên cứu, JMIR mHealth 2026] | Bỏ ghi tay; dữ liệu nhịp / vận tốc | Bài có tạ chưa được kiểm; pin; quyền riêng tư camera |
| **HealthKit mở rộng + CGM không kê đơn** | Stelo ghi vào Apple Health [Tuyên bố, review]; Lingo nối qua bên thứ ba [Tuyên bố] | Nguồn tín hiệu cho thí nghiệm dinh dưỡng ↔ buổi tập | Người dùng CGM là thiểu số; diễn giải sai dễ thành lời khuyên y tế |

---

## 6. Ba moonshot

**M1. Mô hình phản hồi cá nhân (personal response model).** Một mô hình Bayes phân tầng ước lượng, cho từng người,
"thay đổi X thì kết quả Y đổi bao nhiêu, chắc tới đâu", gộp sức mạnh thống kê từ cộng đồng nhưng cá nhân hoá theo dữ
liệu riêng. Cho phép hỏi phản thực ("nếu tôi tập 4 buổi thay vì 3?"). *Vì sao moonshot:* nhân quả từ dữ liệu quan sát
là bài toán mở; cần quy mô người dùng ASCND chưa có. *Bước nhỏ đầu tiên:* E4 + E8 ở §9.

**M2. Koa như tác tử suốt đời, chạy trên máy.** Trí nhớ nhiều năm (phân tầng hồ sơ / sự kiện, như HealthClaw đề xuất
[Nghiên cứu, preprint 2026]), quyền hành động trên lịch, chạy hoàn toàn trên thiết bị. *Vì sao moonshot:* mô hình
trên máy hiện còn nhỏ; trí nhớ dài hạn đúng và an toàn chưa được giải. *Bước nhỏ:* E6 (Koa nhớ 3 điều, người dùng xem
/ xoá được).

**M3. Đơn vị đo "khả năng phục hồi hành vi".** Một chỉ số mới: tốc độ một người quay lại nhịp sau gián đoạn, đo qua
năm. Nếu chứng minh được nó dự đoán sức khoẻ dài hạn tốt hơn "số buổi tập", đó là một *thang đo* mới cho ngành.
*Vì sao moonshot:* cần dữ liệu dọc nhiều năm và hợp tác nghiên cứu. *Bước nhỏ:* tính chỉ số này nội bộ ngay từ người
dùng thử nghiệm đầu tiên.

---

## 7. Ba cơ hội có thể thay đổi cuộc chơi

**(a) Sổ "Cái gì hiệu quả với tôi"** (ý tưởng #1, #5, #6). *Vì sao quan trọng:* đây là thứ duy nhất tăng giá trị theo
thời gian *cho người dùng* chứ không chỉ cho công ty. Đối thủ gần nhất (WHOOP Journal) dừng ở tương quan [Tài liệu].
*Đường kiểm:* E1 (§9) dùng chính Koa Lab vừa làm, thêm bước "thử có chủ đích".

**(b) Dự đoán trước, chấm điểm sau** (#2, #3). *Vì sao:* niềm tin vào AI sức khoẻ đang là điểm yếu chung (Garmin bị
chê, WHOOP tự ghi "AI có thể sai") [Tuyên bố / Tài liệu]. Một app *công bố độ chính xác của chính nó* đảo ngược vấn đề.
*Đường kiểm:* E2.

**(c) Động cơ quay lại** (#9, #26, #31). *Vì sao:* với 92–97 % người rời đi trong 30 ngày, thị trường "người từng dùng
app thể dục" lớn hơn thị trường "người đang tập". ASCND đã có nền (không phạt nghỉ, "Đừng lỡ hai lần", Khởi đầu mới).
*Đường kiểm:* E3 + chỉ số bắc cầu.

---

## 8. Những giả định có thể sai — kể cả của Kiệt và của tôi

| # | Giả định hiện tại | Vì sao có thể sai | Bằng chứng / cách kiểm |
|---|---|---|---|
| 1 | "Thêm tính năng làm sản phẩm tốt hơn" | 223 tệp, 15 khu, 3.536 chuỗi × 3 ngôn ngữ; mỗi tính năng mới trả phí bảo trì mãi | Đếm tính năng được dùng sau khi có 20 người dùng |
| 2 | Cộng đồng là tài sản đang tạm đóng băng | ~10,5 nghìn dòng UI không ai dùng, cần người dùng thật mới có giá trị; Duolingo cho thấy bạn bè 1-1 đủ | Đề xuất: giữ code (luật "không xoá"), nhưng **gỡ khỏi điều hướng**, ghi rõ là nợ |
| 3 | Koa (linh vật) là lý do người ta ở lại | Thú ảo tăng gắn bó ~20 %, chưa thấy tăng kết quả [Nghiên cứu] | Koa phải gắn với cơ chế học; đo: người tương tác Koa có quay lại sau lần lỡ nhiều hơn không |
| 4 | Gains là thang tiến bộ hay | Trừu tượng; Wrapped cho thấy bản sắc ("bạn là kiểu…") lan truyền hơn điểm số | Thử hồ sơ năng lực (#25) cạnh Gains |
| 5 | "Koa Lab" vừa làm là điểm khác biệt | WHOOP Journal làm đúng ngưỡng 5 / 5 từ trước [Tài liệu] | Phải thêm can thiệp có kiểm soát (E1), nếu không thì chỉ ngang bằng |
| 6 | Luật chung đủ tốt cho mọi người | Thời gian hình thành thói quen dao động 4–335 ngày [Nghiên cứu] — một luật không vừa mọi người | E4 (bandit nhắc) đo khác biệt giữa người |
| 7 | AI coach dạng chat là tương lai | Năng lực trả lời đang thành hàng hoá (PH-LLM ngang chuyên gia) | Cạnh tranh ở kiểm chứng, không ở hội thoại |
| 8 | Streak là động lực tốt | Hiệu quả cho Duolingo, nhưng nỗi sợ mất streak là trừng phạt nghỉ trá hình; ASCND đã chọn không phạt | Giữ "nhịp" thay "chuỗi" — đã đúng |
| 9 | (Báo cáo 1 của tôi) "Không mở rộng" | Đúng về *bề rộng*, nhưng tôi đã nhìn nhẹ *chiều sâu*: Evidence Engine nằm *trong* hướng A | Tự sửa: không mở rộng hạng mục, nhưng đổi *bản chất* của vòng lõi |
| 10 | Vấn đề lớn nhất là kỹ thuật / tính năng | Vấn đề lớn nhất là **0 người dùng để đo bất cứ điều gì trong báo cáo này** | Mọi thí nghiệm cấp 2+ phụ thuộc vào có 10–20 người thử. Đây là việc ưu tiên số 1, không phải code |

---

## 9. Lộ trình thí nghiệm

Chỉ số bắc cầu đề xuất cho mọi thí nghiệm: **R7L — tỷ lệ người quay lại tập trong 7 ngày sau lần lỡ đầu tiên.**
Nó đo đúng lời hứa V1 ("giúp tôi tiếp tục khi lịch sống bị đảo lộn") và đúng chỗ ngành thua (rời đi sớm).

### Cấp 1 — nhanh (1–3 ngày, không server mới, không tiền)

**E1. Koa Lab → thí nghiệm có chủ đích**
- *Giả thuyết:* người dùng sẽ làm theo một thí nghiệm 14 ngày xen kẽ A/B nếu chỉ cần một chạm mỗi ngày.
- *Giá trị:* biến tương quan (ngang WHOOP) thành bằng chứng cá nhân.
- *Nền:* N-of-1 [Nghiên cứu]; `KoaLab` hiện có.
- *Nguyên mẫu:* lõi thuần `KoaTrial` (lịch xen kẽ ngẫu nhiên, phân tích Bayes đơn giản) + mock HTML cho Kiệt duyệt.
- *Nguồn lực:* 1–2 ngày agent.
- *Rủi ro:* lịch A/B gây phiền; người dùng quên ngày "B".
- *Thành công:* Kiệt tự chạy 1 thí nghiệm 14 ngày, tuân thủ ≥ 10/14 ngày, kết luận đọc hiểu được.
- *Thất bại:* tuân thủ < 7/14, hoặc kết luận cần giải thích bằng lời.
- *Quyết định kế:* làm UI thật / bỏ.

**E2. Chế độ bóng của Koa (offline, trên dữ liệu đã có)**
- *Giả thuyết:* một mô hình đơn giản (tần suất theo thứ + lần tập gần nhất) đoán "mai có tập không" đúng ≥ 70 %.
- *Giá trị:* nền cho lớp niềm tin; nếu không đoán được thì mọi "AI cá nhân hoá" là nói suông.
- *Nguyên mẫu:* hàm thuần + backtest trên dữ liệu test của tài khoản Kiệt (dữ liệu test, chỉ đọc).
- *Nguồn lực:* 1 ngày. *Rủi ro:* dữ liệu quá ít.
- *Thành công:* Brier score tốt hơn đường cơ sở "luôn đoán theo lịch". *Thất bại:* không tốt hơn đường cơ sở.
- *Quyết định kế:* mở bảng điểm hiệu chỉnh cho người dùng hay không.

**E3. Bộ lọc "hiển nhiên" cho mọi nhận định**
- *Giả thuyết:* lọc nhận định trùng với điều người dùng đã tự thấy (vd trùng với chính định nghĩa của điều kiện) giảm
  số nhận định ≥ 50 % mà không mất nhận định "bất ngờ".
- *Nguyên mẫu:* danh sách luật trong lõi `KoaLab` + test. *Nguồn lực:* nửa ngày.
- *Thành công / thất bại:* Kiệt chấm 20 nhận định mẫu "đáng biết / hiển nhiên"; ≥ 80 % cái còn lại là "đáng biết".

### Cấp 2 — nguyên mẫu (1–3 tuần)

**E4. Bandit lời nhắc** — *Giả thuyết:* chọn giờ / giọng nhắc theo từng người tăng R7L. *Nền:* HeartSteps [Nghiên cứu].
*Nguyên mẫu:* Thompson sampling trên 3 giờ × 2 giọng, có cờ `Experiments` (đã có hạ tầng FNV-1a). *Nguồn lực:* 1 tuần +
**≥ 20 người thử**. *Rủi ro:* quá ít người → kết luận nhiễu. *Thành công:* chính sách học được vượt ngẫu nhiên trên
R7L. *Thất bại:* không khác sau 4 tuần. *Quyết định kế:* mở rộng sang nội dung nhắc.

**E5. Ghi buổi tập bằng câu nói, trên máy** — *Giả thuyết:* Apple Foundation Models phân tích "đẩy ngực 3x8 60kg" đủ
chính xác (≥ 95 % trường) mà không cần `ai-log-parse` trên server. *Nguyên mẫu:* bộ 200 câu mẫu vi/en + so với parser
hiện có. *Nguồn lực:* 1 tuần, cần **máy Mac + iPhone hỗ trợ Apple Intelligence**. *Thất bại:* < 90 % → giữ server.

**E6. Koa nhớ 3 điều** — *Giả thuyết:* hiện công khai "Koa nhớ: bạn thích tập sáng, ghét chạy, đang hồi phục vai" (sửa
/ xoá được) tăng cảm giác "app hiểu mình" (lời hứa V1). *Nền:* Oura Memories [Tài liệu]. *Nguyên mẫu:* mock trước (luật
repo), rồi lõi thuần từ `CoachMemory` hiện có. *Thành công:* Kiệt + 5 người thử trả lời "Koa hiểu tôi" ≥ 4/5.

### Cấp 3 — công nghệ sâu

**E7. Camera đếm lần lặp cho bài có tạ** — *Giả thuyết:* đếm đúng ≥ 95 % lần lặp cho squat / bench có tạ ở góc chéo
1,8–2 m. *Nền:* JMIR mHealth 2026 (bài không tạ) [Nghiên cứu]. *Nguồn lực:* 3–6 tuần, iPhone thật, video có nhãn.
*Rủi ro:* bài có tạ che khung xương; pin; quyền riêng tư. *Thất bại:* < 90 % → bỏ, giữ ghi tay.

**E8. Mô hình phản hồi cá nhân v0** — Bayes phân tầng trên sổ thí nghiệm (E1) của ≥ 30 người. *Nguồn lực:* 1–2 tháng +
người dùng thật. *Thành công:* dự đoán hiệu ứng thí nghiệm của người mới tốt hơn trung bình cộng đồng.

### Cấp 4 — moonshot

**E9. Chỉ số khả năng phục hồi hành vi (M3)** — tính nội bộ từ ngày đầu có người dùng; sau 12 tháng kiểm xem nó dự
đoán việc còn tập ở tháng 12 tốt hơn số buổi tháng 1 không. *Cần:* dữ liệu dọc, có thể hợp tác học thuật.

**E10. Koa tác tử trên máy (M2)** — chỉ bắt đầu khi E2 đạt và E6 được người dùng chấp nhận. *Cần:* mô hình trên máy
lớn hơn thế hệ hiện tại; thiết kế an toàn cho quyền hành động trên lịch.

```mermaid
flowchart TD
  E2[E2 Chế độ bóng] -->|đoán tốt hơn cơ sở| T[Bảng điểm hiệu chỉnh]
  E1[E1 Thí nghiệm có chủ đích] --> L[(Sổ bằng chứng)]
  E3[E3 Lọc hiển nhiên] --> E1
  L --> E8[E8 Mô hình phản hồi cá nhân]
  U{{≥ 20 người dùng thử}} --> E4[E4 Bandit nhắc]
  U --> E8
  E6[E6 Koa nhớ 3 điều] --> E10[E10 Koa tác tử]
  T --> E10
  E8 --> M1((M1))
  E10 --> M2((M2))
  U --> E9[E9 Chỉ số phục hồi hành vi] --> M3((M3))
```

---

## 10. Khuyến nghị của tôi: ASCND nên trở thành gì

**ASCND nên trở thành "app duy nhất biết cái gì hiệu quả với riêng bạn — và chứng minh được".**

- **Giữ:** hướng A, Daily Plan theo luật, Koa, không phạt nghỉ. Đây là nền đúng — luật tất định là điều kiện để chạy
  thí nghiệm sạch.
- **Đổi bản chất vòng lõi:** từ *lập lịch → nhắc → ghi* sang *đề xuất → thử → đo → học → điều chỉnh*. Koa không chỉ
  nói "hôm nay tập gì" mà nói "tuần trước mình thử X, kết quả là Y, nên tuần này mình làm Z".
- **Thu gọn thêm:** gỡ Cộng đồng khỏi điều hướng (giữ code); không thêm khu tính năng mới nào cho tới khi có R7L thật.
- **Không làm:** chatbot sức khoẻ tổng quát (hàng hoá, đối thủ có lợi thế nền tảng), mạng xã hội lớn, tiền thật trong
  cam kết, lời khuyên y tế.
- **Ưu tiên số 1 không phải code:** có 10–20 người thử thật (kể cả qua TestFlight nội bộ khi Apple Developer sẵn sàng).
  Mọi thứ trong báo cáo này đều là giả thuyết cho tới lúc đó.

**Câu định vị đề xuất (để Kiệt quyết):**
> "Koa không đoán bạn là ai. Koa cùng bạn thử, và nhớ cái gì thật sự hiệu quả với bạn."

### Cần Kiệt quyết
1. Có chấp nhận đổi định danh thành "Personal Evidence Engine" (vẫn trong hướng A) không?
2. Làm 3 thí nghiệm cấp 1 (E1–E3) ngay không? (Theo luật repo: E1 làm mock trước.)
3. Gỡ Cộng đồng khỏi điều hướng (giữ code) không?
4. Đường nào để có 10–20 người thử đầu tiên?

### Kiệt đã quyết (popup, 30/11)
1. **Định danh:** chấp nhận — ASCND là "Personal Evidence Engine" có Koa làm giao diện, trong hướng A.
2. **Thí nghiệm cấp 1:** làm cả E1, E2, E3 (E1 làm mock trước theo luật repo).
3. **Cộng đồng:** khoá lối vào, chỉ hiện biểu tượng "đang phát triển"; chỉ mở cho dev.
4. **Người thử:** "Bạn tạo test rồi tự thử" — agent dựng **người dùng mô phỏng** (persona tổng hợp, dữ liệu sinh theo
   luật có seed) để chạy E1–E3 đầu cuối. **Giới hạn phải nói rõ:** mô phỏng kiểm được *cơ chế* (luật, phân tích, độ ổn
   định, giao diện), **không** kiểm được *hành vi người thật* (có làm theo không, có thấy hữu ích không). Mọi kết luận
   từ người dùng mô phỏng được ghi nhãn [Mô phỏng], không bao giờ dùng như bằng chứng về người dùng.

---

## Nguồn

- WHOOP Advanced Labs: [WHOOP press](https://www.whoop.com/us/en/press-center/whoop-launches-clinician-reviewed-advanced-labs), [Quest](https://newsroom.questdiagnostics.com/2025-09-30-WHOOP-Launches-Clinician-Reviewed-Advanced-Labs,-Unlocking-a-Comprehensive-View-of-Human-Health), [TechRadar](https://www.techradar.com/health-fitness/fitness-trackers/whoops-gone-beyond-wearables-to-test-your-blood-integrating-the-results-with-its-ai-powered-app-and-its-latest-evolution-is-smarter-than-ever)
- WHOOP Journal / Behavior Insights: [The WHOOP Journal](https://whoop.com/thelocker/the-whoop-journal), [Behavior insights](https://whoop.com/thelocker/a-new-way-to-see-insights-on-which-behaviors-affect-your-recovery), [Self-experimentation guide](https://www.whoop.com/us/en/thelocker/a-guide-to-self-experimentation-optimizing-your-habits-for-performance/)
- Oura Advisor: [Oura blog](https://ouraring.com/blog/oura-advisor), [Business Wire](https://www.businesswire.com/news/home/20250331565896/en/Oura-Advisor-an-AI-powered-Personal-Health-Companion-Now-Rolling-Out-to-All-Oura-Members)
- Google PH-LLM: [Google Research](https://research.google/pubs/a-personal-health-large-language-model-for-sleep-and-fitness-coaching/), [arXiv](https://arxiv.org/abs/2406.06474v1), [VentureBeat](https://venturebeat.com/ai/google-gemini-proves-a-better-health-coach-than-humans), [Fitbit coach](https://blog.google/products-and-platforms/devices/fitbit/fitbit-ai-personal-health-coach-preview/)
- Apple Foundation Models: [Apple Newsroom 09/2025](https://www.apple.com/newsroom/2025/09/apples-foundation-models-framework-unlocks-new-intelligent-app-experiences/)
- HeartSteps MRT: [PubMed 30192907](https://pubmed.ncbi.nlm.nih.gov/30192907/), [PMC6401341](https://pmc.ncbi.nlm.nih.gov/articles/PMC6401341)
- Duolingo: [Q4/FY2025 results](https://investors.duolingo.com/news-releases/news-release-details/duolingo-reports-fourth-quarter-and-full-year-2025-results), [FY2024 shareholder letter (SEC)](https://www.sec.gov/Archives/edgar/data/1562088/000156208825000039/q4fy24duolingo12-31x24shar.htm)
- N-of-1: [StudyU](https://www.ncbi.nlm.nih.gov/pmc/articles/PMC9297132/), [Tổng quan personalized trials](https://pmc.ncbi.nlm.nih.gov/articles/PMC10673633/), [PREEMPT](https://www.ncbi.nlm.nih.gov/pmc/articles/PMC4367894/)
- Thú ảo / app cai thuốc: [Healio](https://cm.healio.com/news/pulmonology/20241108/adults-use-smoking-cessation-smartphone-app-more-with-access-to-digital-pet-game)
- Strava Year in Sport 2025: [PR Newswire](https://www.prnewswire.com/apac/news-releases/strava-releases-12th-annual-year-in-sport-trend-report-revealing-that-doomscrolling-is-out-movement-is-in-302631163.html), [T3](https://www.t3.com/active/strava-2026-future-and-challenges)
- Bản thân tương lai: [Hershfield 2011, PubMed 24634544](https://pubmed.ncbi.nlm.nih.gov/24634544/), [Future You, arXiv 2405.12514](https://www.arxiv.org/pdf/2405.12514v2)
- Giữ chân app thể dục: [Business of Apps](https://businessofapps.com/data/health-fitness-app-benchmarks), [Adjust](https://www.adjust.com/blog/what-makes-a-good-retention-rate/), [Braze](https://www.braze.com/resources/articles/mobile-app-retention), [UXCam](https://uxcam.com/blog/mobile-app-retention-benchmarks/)
- Garmin Connect+: [TechRadar](https://techradar.com/health-fitness/smartwatches/garmins-new-subscription-ai-feature-is-hilariously-bad-so-far), [Wareable](https://www.wareable.com/garmin/garmin-connect-plus-opinion-not-time-to-panic-yet)
- Implementation intentions: [Meta-analysis PA (PMC6235272)](https://www.ncbi.nlm.nih.gov/pmc/articles/PMC6235272/), [Mental contrasting (PubMed 30879403)](https://pubmed.ncbi.nlm.nih.gov/30879403/)
- Hình thành thói quen: [Singh và cộng sự 2024, PubMed 39685110](https://pubmed.ncbi.nlm.nih.gov/39685110/)
- Camera đếm lần lặp: [JMIR mHealth 2026](https://mhealth.jmir.org/2026/1/e82412/)
- Wrapped 2025: [Music Week](https://www.musicweek.com/digital/read/spotify-wrapped-2025-was-biggest-ever-with-200-million-engaged-users/093178), [IBTimes](https://www.ibtimes.com/record-breaking-spotify-wrapped-2025-sees-200m-engage-500m-shares-day-3792059)
- CGM không kê đơn: [FDA](https://www.fda.gov/news-events/press-announcements/fda-clears-first-over-counter-continuous-glucose-monitor), [MedTech Dive](https://www.medtechdive.com/news/abbott-dexcom-over-the-counter-cgm-launch/719928/), [Techlicious Stelo](https://www.techlicious.com/review/dexcom-stelo-review/)
- Agent sức khoẻ có trí nhớ: [HiMe](https://www.alphaxiv.org/abs/2607.21019), [HealthClaw](https://www.alphaxiv.org/abs/2607.13940)
- Hợp đồng cam kết: [Lund (Stockholm gym)](https://www.lusem.lu.se/article/put-bet-it-self-funded-commitment-contracts-get-people-gym), [Royer, Stehr, Sydnor (NBER w18580)](https://www.nber.org/system/files/working_papers/w18580/w18580.pdf), [NBER w26161](https://www.nber.org/system/files/working_papers/w26161/revisions/w26161.rev2.pdf)
- Fresh-start effect: Dai, Milkman, Riis (2014), *Management Science* — đã dẫn ở báo cáo 1.
