# Quy trình làm một bài 3D (mọi agent làm theo)

Kiệt chốt 15/11/2026, sau ba lần làm lại Dumbbell Shoulder Press. Bài mẫu đã đi hết quy trình:
`artifacts/exercise-visual-system/dumbbell-shoulder-press/` (Kiệt duyệt động tác 15/11, có mẹo trong trình xem).

Mỗi bước có **điều kiện xong**. Chưa đạt thì không sang bước sau. Lỗi dùng chung cho nhiều bài thì sửa ở tầng chung
(`motionlab/`, `pipeline/`, `evs/`) và ghi một dòng vào `MOTION_KIT_LESSONS.md`.

## 0. Chuẩn bị

- Nhánh `claude/<slug>` (hoặc tiền tố của agent) tạo từ `origin/native/ios-rewrite`, theo `AGENTS.md`.
- Đọc `MOTION_KIT.md`, `MOTION_KIT_LESSONS.md` (các luật đánh số) và bài mẫu ở trên.

## 1. Xem video trước (luật 10)

- Mở 2–3 video YouTube ngắn có **người thật** làm bài, trong trình duyệt tích hợp. **Chỉ xem**, không tải về, không chép.
- Bỏ qua video hoạt hình hay CGI: đó là sản phẩm của bên khác, không phải tham chiếu kỹ thuật.
- Dừng khung bằng `video.currentTime` ở **đáy, giữa, đỉnh**. Xem đủ các góc video có: trước, bên, sau.
- Ghi lại từng chi tiết nhìn thấy:
  - dụng cụ và góc ghế;
  - độ sâu ở đáy;
  - vị trí khuỷu so với cổ tay và vai;
  - hướng xoay tay;
  - bả vai (hạ, kéo sau);
  - đầu, lưng, bàn chân;
  - hai dụng cụ có chạm nhau không.
- Đọc cả phụ đề và mô tả video: thường có con số ("elbows tucked about 45 degrees").
- **Xong khi:** có bảng chi tiết, mỗi dòng ghi rõ video nào, mốc giây nào.

## 2. Tìm kiếm để kiểm lại

- Tìm kiếm web (ACE, ExRx, Muscle & Strength, bài của huấn luyện viên) để đối chiếu **từng chi tiết** ở bước 1.
- Nguồn mâu thuẫn nhau thì ghi cả hai, rồi chọn theo video người thật và nguồn có uy tín hơn. Ghi lý do chọn.
- **Xong khi:** mọi chi tiết đều có ít nhất một video và một trang web đồng ý.

## 3. Ghi vào `exercise.json`

- **Dụng cụ là một phần của bài.** Ghế có `setup` (góc lưng, độ cao, vị trí) và `role`. Cần mẫu mới thì thêm vào
  `config/equipment.json` (ví dụ `utility_bench_70`).
- Cập nhật `technical_cues`, `common_mistakes` và `phase_cues` theo bước 1–2.
- Thêm vào `motion_provenance`:
  - tên video, mã video, các mốc giây đã xem;
  - các trang đã đối chiếu;
  - `"license": "facts (watched only…)"`.
- Không ghi tên thương hiệu.

## 4. Mô phỏng

- Chỉnh tham số trong `motionlab/families/<họ>.py`. Mỗi tham số có chú thích nguồn (video, trang, hoặc ghi chú của Kiệt).
- Thông số phải khớp nhau giữa template và dụng cụ (ví dụ `back_pad_angle_from_vertical_deg` với `back_angle_from_vertical_deg`).
- Lệnh: `python3 pipeline/factory.py build <thư mục>`.
- **Xong khi:** QA đạt. Lỗi nào còn lại phải là lỗi đã biết, có ghi lý do.

## 5. Soi bằng mắt, so với video

- Lệnh: `python3 pipeline/factory.py eye <thư mục>`. Tạo `observer_sheet.png`: tầm mắt người đứng 1,6 m, 5 góc × 3 khung.
- Xem thêm `review_sheet.png` (8 góc).
- So **từng ô** với khung video tương ứng: độ sâu, khuỷu, ghế, đầu, chân, khoảng cách hai dụng cụ.
- Kiểm cả người, theo luật trong `MOTION_KIT_LESSONS.md`: tay, lưng, chân, dáng đứng.
- **Xong khi:** không còn điểm nào khác với video.

## 6. Đưa vào app

Dạng khối (từ 16–17/11, chi tiết ở `MODULAR_3D_PLAN.md`):

- Xuất chuyển động: `export_usdz.py --split` → `<id>_motion.usdz` + `<id>_equipment.json`. Chép vào `apps/ios/ASCND/Resources/ExerciseDemos/` cùng `_poster.jpg`.
- Dữ liệu bài (tên, góc máy, vai trò cơ, ghi chú Lab): sửa `exercise.json` rồi chạy `python3 pipeline/export_app_demos.py`. Không sửa Swift.
  - Từ 20/11 mỗi bài ra **nhiều tệp độc lập**: `<id>_demo.json` (lõi) + khối `<id>_tips.json` / `<id>_tempo.json` / `<id>_mistakes.json` (chỉ khi bài có) + `demo3d_index.json` (thứ tự + mã băm từng tệp). Sửa một mẹo chỉ đổi `<id>_tips.json`.
  - Hình dạng từng tệp: `schemas/demo3d_*.schema.json` (JSON Schema). Bộ xuất tự kiểm khi có `jsonschema` (`pip install jsonschema` trong môi trường riêng).
  - Kiểm trước khi đẩy: `python3 pipeline/export_app_demos.py --check` và `node apps/ios/tools/demo3d-content.mjs` (cả hai nằm trong cổng CI).
- Bản đồ cơ đổi thì chạy `python3 pipeline/export_muscle_shader_maps.py`.
- **Cuối cùng, sau mọi lần xuất vào app:** `Blender -b --factory-startup --python pipeline/slim_app_usdz.py`. Lệnh này bỏ texture thừa, cho phòng dùng chung hình học, bỏ pháp tuyến của phòng, lọc khung chuyển động (lệch tối đa 0,25°). Chạy lại nhiều lần không sao: file đã rút gọn thì bỏ qua.
- Lab: ghi chú "chờ Kiệt xem lại" trong `exercise.json` (`app_demo`).

## 7. Kiểm trên simulator

- Build theo `apps/ios/docs/AGENT_SESSION.md` §6. Đặt `-derivedDataPath` ra ngoài repo.
- **Cài theo UDID của máy, không dùng `booted`.** Thường có nhiều simulator cùng chạy, và `booted` có thể cài nhầm máy
  (15/11 đã cài nhầm sang máy iPhone 17 Pro).
- So `shasum` của file USDZ trong app (`xcrun simctl get_app_container <UDID> <bundle id>`) với file trong `Resources`.
- Chụp màn hình bằng `xcrun simctl io <UDID> screenshot`, vì bảng simulator có thể bị đứng hình.
  Nếu đứng thì `detach` rồi `attach` lại cho Kiệt.
- Mở **Lab → 3D** → bài → trình xem. Xoay đủ các góc.
- **Xong khi:** trình xem chạy bản mới (đúng mã file) và động tác giống với tờ soi.

## 8. Kiệt duyệt

- Mở trình xem trên simulator cho Kiệt, báo những gì đã đổi, và chờ Kiệt.
- Kiệt góp ý thì quay lại bước 1 hoặc bước 4. Ghi góp ý vào `agent_review.owner_feedback`, thêm dòng vào `MOTION_KIT_LESSONS.md`.
- Kiệt duyệt thì:
  - `exercise.json`: đặt `agent_review.status = "owner_approved_motion"` và `owner_approval = {motion, by, date}`;
  - `exercise.json` → `app_demo.review` (dấu xanh trong Lab): `checked` có "Kiệt duyệt động tác <ngày>", `remaining` ghi lỗi còn lại; chạy `export_app_demos.py`.

## 9. Mẹo trong trình xem (chỉ làm sau khi Kiệt duyệt động tác)

- **Số mẹo:** 4–5, rút từ bước 1–2. Mỗi mẹo là một điều người tập phải làm đúng (ghế, vai, khuỷu, độ sâu, thân…).
- **Mã mẹo** (`id`): chữ thường + `_`, có tiền tố theo bài (`press_bench`…), không trùng chữ khung của app (`how`, `why`, `unverified`).
- **Điểm neo:** trong `exercise.json` → `app_demo.tips` (`id`, `anchor`). Chạy `pipeline/tip_anchors.py` để thêm `joint` + `offset` (điểm đi theo khớp khi động tác chạy).
  - Lấy toạ độ: `Blender -b <thư mục>/<id>_master.blend -P pipeline/dump_anchor_points.py -- 0`, đổi sang Y-up `(x, z, -y)`, đẩy ra ngoài da.
  - Không đặt ở **phần dưới màn**, vì bảng cơ che mất.
- **Chữ** (từ 20/11, không còn trong `Localizable.xcstrings`): `<thư mục bài>/content/tips.json`, mỗi mẹo đủ **en, es, vi**:
  `{"<id>": {"vi": {"title", "body", "how": [bước 1, bước 2], "why", "avoid"}, "en": {…}, "es": {…}}}`. Số bước như nhau ở mọi ngôn ngữ.
- **Clip lỗi sai:** thư mục bài riêng có `mistake_demo` (`of`, `id`, `fault_joints`) + `content/mistake.json` (`title`, `body`, `fix` × en/es/vi).
- Chạy `python3 pipeline/export_app_demos.py`. Cổng `apps/ios/tools/demo3d-content.mjs` đỏ khi thiếu ngôn ngữ, chữ rỗng, mã trùng, thiếu tệp chuyển động.
- Kiểm trên simulator:
  - bấm nút bóng đèn: trên người hiện các chấm có số, mỗi mẹo một chấm (Kiệt 17/11, không còn nhãn chữ và dây nối);
  - mỗi chấm phải nằm đúng vùng trên người;
  - không có chấm nào chồng nhau;
  - chạm một chấm và đọc đủ Cách làm / Vì sao / Tránh trong thẻ ở đáy màn, ở cả tiếng Việt và tiếng Anh.

## 10. PR và báo cáo

- Mở PR vào `native/ios-rewrite`. Chờ CI xanh trên đúng commit cuối, rồi gộp tay bằng **merge commit**.
- Không dùng `--auto`, không squash.
- Báo lên #527 theo **thấy / đổi / kiểm / NOT RUN**: ghi các video và trang đã xem, kết quả QA, simulator.
- Có chạm tới hạn chế hay việc hoãn thì cập nhật `apps/ios/docs/CONSTRAINTS_AND_DEFERRED.md`.

## Nhân vật tự nặn: sửa từng vùng (28/12/2026)

Bộ mã ở `artifacts/exercise-visual-system/figure/`. Da được tính theo 12 vùng (đầu, ngực, bụng, vai, khuỷu, bàn tay, hông, đùi, gối, cẳng chân, bàn chân, quần), mỗi vùng một tệp nhớ. Sửa vùng nào chỉ tính lại vùng đó.

1. `Blender -b -P build.py -- figure.blend .005`: dựng lại hình (khoảng 25 giây), chỉ cần khi sửa `sculpt.py` hay `build.py`.
2. `python3 cook.py figure.blend squat <thư mục nhớ>`: tự tìm và tính lại các vùng đã cũ, rồi ghép. Thêm `--only knee` khi đang thử (giữ nguyên phần còn lại), `--redo knee` để ép tính lại.
3. Lỗi riêng của một vùng thì vá trong `regions.py` (`fix_knee`, `fix_shorts`…): chỉ mất vài giây.
4. Trước khi xuất, chạy lại bước 2 không kèm `--only` tới khi báo `to do: nothing`.
5. `Blender -b figure.blend -P export_app.py -- <ExerciseDemos> back_squat squat <thư mục nhớ>/squat.npz` (id bài, rồi tên module), rồi xem trong simulator ở cả bốn góc.

### Nâng cấp sau này mà không dựng lại tất cả (Kiệt 28/12)

`python3 rebuild.py` cập nhật mọi bài, chỉ làm lại phần đã đổi; `--check` chỉ liệt kê phần đã cũ. Mỗi lớp đứng riêng:

| Đổi gì | Phải làm lại |
|---|---|
| Phòng, ánh sáng, sàn, màu cơ, màu quần, chữ | Không có gì, chỉ build app |
| Tạ, ghế, giá | Riêng thiết bị đó (`export_stand.py`) |
| Động tác một bài | Da và tệp của bài đó |
| Hình một chỗ trên người (ví dụ xương bánh chè) | Vùng đó và vùng kề ở mọi bài (đã thử: 3 trên 12 vùng), rồi xuất lại tệp |
| Cách tính da (`flex.py`) hoặc đổi hẳn nhân vật | Tất cả, nhưng động tác, thiết bị, chữ và phòng giữ nguyên |

- Bộ nhớ đệm ở `~/.cache/ascnd-figure` (khoảng 110 MB mỗi bài), không để trong `/tmp`. Mất thì chạy lại lệnh là có.
- Sau khi chạy phải mở từng bài trên simulator nhìn bằng mắt: ngày 28/12 mọi bước kiểm đều xanh mà da vẫn bị kéo thành sợi. `export_app.py` giờ từ chối da tính cho một bản thân khác.
- Bài mới phải thêm vào `EXERCISES` trong `rebuild.py`.
- Dựng hình hai lần phải ra cùng thứ tự điểm. Đừng dùng `set` của Python khi đưa điểm cho Blender: thứ tự xáo trộn làm mọi tệp của app đổi theo.

### Thêm một bài mới

1. Viết `figure/<bài>.py` theo mẫu `bench.py`: `timeline(fps)` (các pha) và `frame(i)` (tư thế). Đặt nhịp nhanh chậm ngay trong `frame()` để tay và tạ luôn khớp nhau.
2. Đo góc khớp ở đáy và ở đỉnh, so với nguồn; đo khoảng hở ở mọi chỗ chạm (tay với đòn, đòn với ngực, lưng với ghế).
3. `cook.py` với tên module mới, rồi `export_app.py` như trên.
4. Có ghế hay giá đứng yên: `Blender -b <tệp thiết bị>.blend -P export_stand.py -- <ExerciseDemos> <tên> <vật thể,vật thể>`, rồi ghi `"stand": "<tên>"` trong `<bài>_guide.json`.
5. Người nằm hay lệch tâm: đặt `center` (mét, tâm xoay trước–sau) và `heights` (khung hình từng góc) trong cùng tệp.
6. Thêm tệp mới thì phải chạy lại `xcodegen generate`; quên bước này app vẫn mở bản cũ mà không báo lỗi.
7. Bài chỉ có trên nhân vật tự nặn (không có tệp USDZ cũ, như Push-up): `"figure_only": true` trong `app_demo` của `exercise.json`; bỏ `equipment` trong tệp hướng dẫn nếu không cầm gì.
8. Bài nằm: `rise` nâng sàn lên giữa khung (phần chiều cao màn), `shadow` kéo bóng dài theo thân (lần, so với bóng người đứng), `contacts` là bóng nhỏ ở chỗ tay chân chạm sàn (`[x, z, rộng, dài]`, mét).
9. Đi rồi về cùng một đường (Push-up): đặt `RETURNS = True` trong module, chỉ cần giải nửa đường đi.
10. Bài dùng dây kháng lực (Band Pull-apart): module có `grip(i)` trả `(M, P, Q)`, tệp hướng dẫn đặt `"band": true` và bỏ `equipment`; app tự vẽ dây (`FigureBand.swift`, cùng số với `strip()` trong module). Muốn nhìn gần một chỗ thì thêm `focus` (độ cao, mét) vào bước.
11. Màn 3D chỉ có một phòng tối, dùng cho cả chế độ sáng và tối (Kiệt 28/12). Chỉ cần soi một nền; ảnh đại diện chụp từ phòng này.
12. Bài tạ đơn: dùng khung chung `figure/db.py` (tay nắm, thân, chân) và viết `marks(i)` trả về tâm tay cầm, trục về phía ngón cái, hướng lòng bàn tay; tệp hướng dẫn đặt `"equipment": "dumbbell_12kg", "pair": true`.
    Bài tạ đòn thì không viết `marks`: `frame(i)` trả luôn vị trí đòn. Pha gập sâu thì xếp `KEYS` bắt đầu từ tư thế đứng.
    Ảnh bìa: `python3 poster.py <bài>`, thêm góc máy của bài vào `SHOT`.
13. Trước khi báo xong, soi cận khuỷu, từng ngón tay, gối, ngón chân, vai, lưng, hông ở đầu, giữa, cuối pha. Hài hoà quan trọng hơn cơ to (Kiệt 28/12).
14. **Làm từng bài một theo `REVIEW_CHECKLIST.md`** (Kiệt 28/12): soi ở 0, 25, 50, 75, 100 % bằng ảnh lớn, sửa xong thì soi lại từ đầu,
    chưa đạt hết thì không sang bài khác, không kết luận vội. Mọi con số (góc, thông số trong tài liệu) chỉ để tham khảo; quyết định bằng cách
    nhìn nhân vật với tỷ lệ và giới hạn của chính nó. Lỗi do nhân vật thì sửa thẳng nhân vật, không cần hỏi.
