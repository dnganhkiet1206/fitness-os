-- Planned workout time of each weekday (Kiệt 03/12/2026).
-- Adds a nullable local wall-clock time to the weekly template `routine_days`. NULL = not set: the
-- app then learns the hour from past sessions on that weekday, as before. Additive only; existing
-- rows and older app builds are unaffected (they never send or read the column).
--
-- Giờ tập dự định của từng thứ trong tuần. Cột giờ địa phương (không múi giờ), có thể NULL = chưa
-- đặt — app vẫn học giờ từ các buổi đã ghi của thứ ấy. Chỉ thêm cột; hàng cũ và app cũ không đổi.
-- App gửi `start_time` riêng một lệnh khi người dùng đặt giờ; các lệnh gán buổi / deload không gửi
-- cột này nên upsert không xoá giờ đã đặt.
ALTER TABLE public.routine_days ADD COLUMN IF NOT EXISTS start_time time;
