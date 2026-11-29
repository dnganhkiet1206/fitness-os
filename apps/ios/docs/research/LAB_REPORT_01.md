# Phòng thí nghiệm ASCND · Báo cáo số 1

Ngày: 29/11/2026. Theo chỉ thị "Nhà khoa học điên" của Kiệt (chat 29/11). Bản trình bày đầy đủ hơn (riêng tư) có trên claude.ai; tệp này là bản lưu trong repo để mọi agent đọc được.

Đi kèm, không lặp lại: [`ENGAGEMENT_RESEARCH.md`](ENGAGEMENT_RESEARCH.md) (02/11: Duolingo, Finch, Lally, thông báo) và [`WEEK_RULES_EVIDENCE.md`](WEEK_RULES_EVIDENCE.md).

**Quy ước nhãn** (như `ENGAGEMENT_RESEARCH.md`): **[Đo được]** thử nghiệm có số liệu, do nguồn gốc công bố · **[Nghiên cứu]** bài bình duyệt · **[Tài liệu]** tài liệu chính thức mô tả tính năng · **[Tuyên bố]** công ty / bài review nói, không kiểm chứng · **[Giả thuyết]** suy luận của báo cáo này cho ASCND, chưa ai kiểm.

---

## Kết luận trước

1. **Nút thắt là bằng chứng, không phải ý tưởng.** Khoảng 195 nghìn dòng Swift, 0 người dùng thật. Nhiều ý tưởng "viễn tưởng" đã có một phần trong code: coach có trí nhớ (`CoachMemory`), gợi ý theo ngày (`SmartNudges`), điểm sẵn sàng từ HRV / nhịp tim nghỉ, Daily Plan Engine.
2. **Việc có bằng chứng mạnh nhất lại nhỏ nhất: "Đừng lỡ hai lần".** Megastudy phòng gym (Nature 2021): can thiệp tốt nhất là thưởng nhỏ khi quay lại ngay sau một lần lỡ. ASCND từng chờ tới ngày nghỉ thứ 3. → **Đã làm 29/11** (#1038 câu chữ; #1042 thưởng Gains dạng thí nghiệm, đang tắt).
3. **Không mở rộng thành "nền tảng phát triển bản thân" lúc này.** Hướng A (app tập luyện có Koa, `PRODUCT_DECISION_V1.md`) đúng. Tầm nhìn lớn dùng để làm vòng lõi sâu hơn, không làm nó rộng ra.

## 1. Hiện trạng đo được (repo 29/11)

| Chỉ số | Giá trị |
|---|---|
| Dòng Swift toàn app | ~195k |
| Người dùng thật / TestFlight | 0 / chưa |
| Cộng đồng (UI + core) | ~17k dòng, khu vực lớn nhất, dù đang hoãn → **đóng băng** (Kiệt 29/11) |
| Koa (core + UI) | ~23k dòng, trọng tâm đã chốt |
| Sự kiện PostHog | ~30, phủ vòng lõi (buổi đầu, quay lại, Tạm nghỉ, mốc Koa) |
| Edge function | 13, 6 cái gọi AI (model nhẹ, Gemini Flash) |

**Chưa có (29/11, trước đợt PR):** phản ứng khi lỡ một buổi theo lịch (đã làm #1038); phân tích hành vi nào đi kèm phục hồi tốt hơn (chỉ có xu hướng 7 ngày); đề xuất dời lịch tự động (dời buổi là thao tác tay `PlanEdits`); cờ thí nghiệm A/B (đã làm #1039).

## 2. Phát hiện về sản phẩm đối thủ

1. **Finch, đối thủ gần Koa nhất, không phải Whoop.** **[Tuyên bố, bên thứ ba]** ước tính ~10 triệu người dùng hằng tháng, D1/D7 54% / 37% (Sensor Tower qua Deconstructor of Fun), cao hơn Duolingo 51% / 35%. Cơ chế "hẹn giờ": chim đi phiêu lưu, widget báo khi về; không bao giờ phạt. *Bài học:* widget Koa hiện chỉ hiển thị trạng thái; cần một lý do để quay lại xem mà không dùng nỗi sợ mất mát. ([nguồn](https://www.deconstructoroffun.com/blog/x0hd2ssr80y5n7gv0w967pg7hwd7tl))
2. **Duolingo thắng nhờ nhiều thí nghiệm nhỏ.** **[Đo được, tự báo cáo]** bandit chọn lời nhắc (Yancey & Settles, KDD 2020): +0,5% DAU, +2% giữ chân người mới. *Bài học:* cần cờ thí nghiệm trước ngày có người dùng. ([nguồn](https://research.Duolingo.com/papers/yancey.kdd20.pdf))
3. **Whoop nói thẳng là tương quan.** **[Tài liệu]** Behavior Insights liên kết hành vi tự ghi với phục hồi; cần ≥ 5 "có" và ≥ 5 "không" trong 90 ngày; Whoop tự nói có thể có yếu tố gây nhiễu. *Bài học:* thí nghiệm cá nhân trung thực hợp quy tắc "thiếu dữ liệu thì nói rõ". ([nguồn](https://whoop.com/thelocker/a-new-way-to-see-insights-on-which-behaviors-affect-your-recovery))
4. **Fitbod: phục hồi theo nhóm cơ là thứ nhìn thấy được.** **[Tuyên bố]** % phục hồi từng nhóm cơ, tự tăng / giảm tải; số hiệu quả trên blog là dữ liệu nội bộ. *Bài học:* `OverloadQuest` và mô hình cơ 3D của ASCND chưa nói chuyện với nhau. ([nguồn](https://help.fitbod.me/hc/en-us/sections/360001078993-How-Fitbod-Works))
5. **Strava Athlete Intelligence: AI chỉ đọc lại số liệu bị gọi là vô dụng.** **[Tuyên bố]** báo chí lúc ra mắt (10/2024) gọi là "pointless"; Strava tự công bố > 80% thấy hữu ích (khảo sát trong app). *Bài học:* AI có giá trị khi nói điều người dùng chưa biết hoặc nên làm gì tiếp — đúng quy tắc AI của V1. ([nguồn](https://cyclingweekly.com/news/strava-says-its-new-ai-feature-is-not-a-novelty-but-i-think-its-pointless))

**Khoa học hành vi (ngoài đối thủ):**
- **[Nghiên cứu]** Megastudy (Milkman và cộng sự, *Nature* 2021, 61.293 hội viên, 54 chương trình 4 tuần): ~45% chương trình tăng số buổi 9–27%; mạnh nhất là thưởng nhỏ khi quay lại ngay sau một buổi lỡ (+27% theo Wharton); chuyên gia dự đoán sai chương trình nào thắng. ([CMU](https://www.cmu.edu/dietrich/news/news-stories/2021/megastudy-exercise.html), [Wharton](https://knowledge.wharton.upenn.edu/podcast/knowledge-at-wharton-podcast/how-science-can-help-you-keep-your-fitness-goal/))
- **[Nghiên cứu]** Hiệu ứng khởi đầu mới (Dai, Milkman & Riis, *Management Science* 2014): số lần tới phòng gym tăng sau mốc đầu tuần, đầu tháng, đầu học kỳ, sinh nhật. ([PDF](https://faculty.wharton.upenn.edu/wp-content/uploads/2014/06/Dai_Fresh_Start_2014_Mgmt_Sci.pdf))
- Lally 2010 (một lần lỡ không làm hỏng thói quen): xem `ENGAGEMENT_RESEARCH.md` §3.

## 3. Ý tưởng, cơ hội, moonshot

Độ phức tạp: S ≤ 3 ngày · M ~1–2 tuần · L > 2 tuần (ước, một người).

| Ý tưởng | Loại | Bằng chứng | Phức tạp | Trạng thái |
|---|---|---|---|---|
| **Đừng lỡ hai lần** — hôm sau một buổi lỡ, Koa mời quay lại ngay | Thực tế | Megastudy; Lally | S | **Đã làm** #1038; thưởng Gains #1042 (thí nghiệm tắt) |
| **Khởi đầu mới đúng mốc** — vắng ≥ 7 ngày thì mời "trang mới" vào thứ Hai / mùng 1 / hết Tạm nghỉ | Thực tế | Dai et al. 2014 | S | Kiệt chọn 29/11 |
| **Dời lịch thông minh** — lỡ buổi thì đề xuất xếp lại tuần, một chạm chấp nhận | Thực tế → táo bạo | Lời hứa V1; **[Giả thuyết]** | M | Kiệt chọn 29/11; mock trước |
| **Mô phỏng hành trình Gains** — "giữ nhịp: Lifter tháng 2; +1 buổi: sớm hơn ~3 tuần" | Thực tế | `KoaGains.compute` tất định (test thuộc tính G1–G9) | S–M | Kiệt chọn 29/11; mock trước |
| **Phòng thí nghiệm của Koa** — thí nghiệm cá nhân, ngưỡng 5 / 5, ghi "tương quan" | Táo bạo | Whoop Behavior Insights | M | Kiệt chọn 29/11; mock trước |
| **Kế hoạch dự phòng của người dùng** — "nếu bận thì…" đặt lúc lên lịch | Thực tế | Megastudy (nhắc lên kế hoạch); **[Giả thuyết]** | M | Chưa |
| **Nhịp sống của bạn** — dự báo ngày dễ lỡ từ lịch sử của chính người đó | Táo bạo | **[Giả thuyết]**; cần ≥ 4 tuần dữ liệu / người | M–L | Chờ dữ liệu thật |
| **Koa đi phiêu lưu** — widget báo khi Koa về, không phạt | Táo bạo | Finch (**[Tuyên bố]**) | M | Chưa; cần mock art Koa |
| **Moonshot: bản sao số của cơ thể tập luyện** — mô hình riêng từng người (khởi điểm: impulse-response của Banister, thập niên 1970), thử "nếu tuần sau tập thế này" kèm khoảng không chắc chắn | Moonshot | **[Giả thuyết]**; chưa kiểm cho người tập tạ nghiệp dư | Nghiên cứu | Chỉ thử ngược khi có ≥ 20 người × 3 tháng |

## 4. Điểm yếu

1. **Không có người dùng, nên không có sự thật để định hướng.** GĐ4 (D7 / D28, quay lại sau gián đoạn) chưa đo được; mỗi tính năng thêm vào là giả thuyết chưa kiểm cộng chi phí bảo trì.
2. **Phần lớn code nằm ở chỗ chiến lược đã thu gọn.** Cộng đồng ~17k dòng → **đóng băng** (Kiệt 29/11, `CONSTRAINTS_AND_DEFERRED.md` mục 3).
3. **Lời hứa cốt lõi từng chỉ giữ một nửa** ("giúp tôi tiếp tục khi lịch đảo lộn"): app chờ 3 ngày mới phản ứng, dời buổi phải làm tay. Nửa đầu đã sửa (#1038); nửa sau là Dời lịch thông minh.

## 5. Cơ hội kỹ thuật

1. **Test thuộc tính cho Daily Plan** → **đã làm** #1037 (P1–P10, 10 / 10 phép thử ngược bị bắt).
2. **Cờ thí nghiệm trước ngày có người dùng** → **đã làm** #1039 (gán nhóm FNV-1a, nhãn `exp` qua `TelemetryScrubber`).
3. **Bộ máy "mẫu hình cá nhân" chạy trên máy** (hàm thuần trong ASCNDCore, không tốn server, dữ liệu sức khoẻ không rời máy): nền chung cho Phòng thí nghiệm, Nhịp sống, Dời lịch thông minh.

## 6. Chỗ không đồng ý với chỉ thị

- "Một trong những nền tảng phát triển bản thân có ảnh hưởng nhất thế giới" mâu thuẫn với hướng A đã chốt 21/10. Sản phẩm thắng nhờ làm một việc tốt hơn hẳn mọi người rồi mới mở rộng.
- "Dự đoán khi nào người dùng sắp bỏ cuộc" không làm được bằng máy học khi chưa có ai bỏ cuộc để học; bản trung thực là thống kê trên lịch sử của từng người.
- Megastudy cho thấy chuyên gia đoán sai can thiệp nào thắng; cách duy nhất để biết là thử với người thật — vì vậy việc số 0 của lộ trình là TestFlight, không phải code (Kiệt 29/11: chưa).

## 7. Quyết định của Kiệt (29/11)

Ghi đủ ở `CONSTRAINTS_AND_DEFERRED.md` (dòng 29/11) và #527: TestFlight chưa; đóng băng Cộng đồng; giữ luật thưởng ngày nghỉ 29/10; giữ `makeFoodSearch`; Outbox để nguyên; thay cách cài Periphery (#1040); thí nghiệm đầu tiên `missed_bonus` (tắt); đợt 2: Khởi đầu mới, Dời lịch thông minh, Mô phỏng Gains, Phòng thí nghiệm của Koa (mock trước), dọn code chết đợt 2.
