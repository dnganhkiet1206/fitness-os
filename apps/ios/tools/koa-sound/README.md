# Tiếng của phòng Koa

**Giọng Koa** (`koa-boop-1…3`, `koa-yawn`, `koa-cheer`, `koa-land`) tự tổng hợp bằng `voice.py`: giọng
hoạt hình mô phỏng tiếng ừm mũi, khàn của koala. Không dùng bản ghi koala vì chưa tìm được bản CC0 rõ
nguồn. Kiệt yêu cầu ngày 31/10; đổi tính cách giọng thì sửa `CUES`, rồi cho Kiệt nghe trên máy.

**Tiếng Kenney** (www.kenney.nl, CC0 1.0, không bắt buộc ghi công):

| File | Gốc | Bộ | Xử lý bằng ffmpeg |
| --- | --- | --- | --- |
| `ASCND/Resources/Sounds/koa-click.wav` (công tắc đèn) | `click2` | UI Audio | `highpass=f=250,alimiter=limit=0.7` |
| `tools/koa-sound/thud.wav` (tiếng bịch trong `koa-land`) | `bong_001` | Interface Sounds 1.0 | `lowpass=f=1200,alimiter=limit=0.7` |

Nguồn: https://kenney.nl/assets/interface-sounds, https://kenney.nl/assets/ui-audio; bản trên GitHub
`Calinou/kenney-interface-sounds`, `Calinou/kenney-ui-audio`.

**Tiếng của căn phòng** (Kiệt 04/11: bước chân nhẹ, nhiều tiếng cho phòng sống động; nhạc nền đã bỏ vì
nghe ảm đạm) tự tổng hợp bằng `room.py`: `koa-step-*` (bục: `koa-step-wood-*`), `koa-snore` (4 giây lặp, phòng ngủ),
`koa-amb-day` / `koa-amb-night` (30 giây lặp, tuần hoàn nên không có chỗ nối), và tiếng lẻ `koa-rustle`,
`koa-coin`, `koa-sweep`, `koa-hop`, `koa-car`, `koa-creak`, `koa-buzz`, `koa-tick`, `koa-bird`. Không bản ghi,
không giấy phép. Chạy: `python3 tools/koa-sound/room.py`; độ to trong app ở `KoaSound.Cue.volume`.

**Giọng nói có ngữ điệu** (21/12/2026): `koala.py` tạo thêm `koa-talk-low-1/2` (G4, A4), `koa-talk-rise`
(lên giọng cuối câu hỏi), `koa-talk-fall` (hạ giọng cuối câu kể). App ghép câu bằng `KoaTalk.melody`
(ASCNDCore): đi từng bậc trên thang của giọng (`low` mệt / ngượng, `warm`, `bright` reo vui), lên rồi lắng,
không lặp nốt liền nhau — như Animalese, cao độ đổi có quy luật thay vì ngẫu nhiên.

**Soát và làm sạch** (21/12/2026): tạo lại tiếng nào thì chạy `python3 tools/koa-sound/master.py` (bỏ lệch DC,
fade 1,5 ms / 12 ms ở đầu / cuối để hết tiếng tách, đỉnh ≤ -1 dBFS; vòng lặp nền không fade). Test app
`KoaSoundAssetsTests.everySoundIsClean` chặn tệp chưa làm sạch.

Vòng nền không có con vật nào (24/12/2026): dế và chim lặp mỗi 30 giây nghe như một con kêu mãi.

**Tiếng tập tạ** (24/12/2026): `lift.py` tạo `koa-lift-grip` (nắm tạ), `koa-lift-bar` (đòn tạ xê ở đáy động tác gánh),
`koa-lift-bell` (tạ đơn về tới đùi), `koa-lift-breath` (thở ra), `koa-lift-set`
(bánh tạ chạm bục), `koa-lift-down` (đặt tạ xuống). Tổng hợp bằng numpy, không bản ghi, không giấy phép. Thời điểm kêu
ở `KoaLift.sounds(from:to:)` (ASCNDCore), độ to ở `KoaSound.Cue.volume`.

**Tiếng các cảnh diễn** (24/12/2026): `play.py` tạo `koa-play-rope` (dây lướt sàn), `koa-play-roll` (bóng lăn), `koa-play-bounce`
(bóng nảy), `koa-play-sniff` / `koa-play-sneeze` (khịt mũi, hắt hơi) và `koa-play-groove.m4a` (nhạc nhún nhảy, 100 nhịp / phút, 24
phách, khớp `KoaPlay.beat`). Tổng hợp bằng numpy, không bản ghi, không giấy phép. Thời điểm kêu ở `KoaPlay.marks` (ASCNDCore).
