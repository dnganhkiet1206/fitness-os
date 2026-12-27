#!/bin/zsh
# Chụp lại màn hình app cho web bằng backend giả của bản Debug, giao diện tối: src/img/app/{vi,en,es}-{plan,set,done,gains,consent}.webp.
# Cần: bản Debug đã cài trên simulator đang mở (UDID ở tham số 1, iPhone 17 / 17 Pro), magick, cwebp.
# Làm tay một lần trước khi chạy: đóng thẻ "Bắt đầu với ASCND" và trả lời hộp thoại "Mở trong ASCND Dev?".
# Mỗi thứ tiếng: chạm "Bắt đầu buổi tập" rồi Enter; chạm "Xong set" rồi Enter ngay khi chữ "XONG SET!" còn trên màn;
# chạm tab Tiến bộ rồi Enter.
set -e
U=$1; B=com.ascnd.fitnessos.dev; OUT=${0:a:h}/../src/img/app; T=$(mktemp -d); trap "rm -rf $T" EXIT
[[ -n $U ]] || { echo "Dùng: capture-app-screens.sh <UDID>"; exit 1 }
xcrun simctl status_bar $U override --time 9:41 --batteryState charged --batteryLevel 100 --wifiBars 3 --cellularMode notSupported
start() { xcrun simctl launch --terminate-running-process $U $B -uiTestFakeBackend -uiTestDark -lab.showsLab NO -AppleLanguages "($1)" -AppleLocale $1 ${@:2} >/dev/null; sleep 7 }
shot() { xcrun simctl io $U screenshot $T/$1.png >/dev/null 2>&1 }
for l in vi en es; do
  start $l; xcrun simctl openurl $U ascnd:///workouts
  read "?[$l] Chạm 'Bắt đầu buổi tập' rồi bấm Enter "; shot set
  read "?[$l] Chạm 'Xong set' rồi bấm Enter "; shot done
  start $l -uiTestAskAI; xcrun simctl openurl $U ascnd:///scan-food; sleep 5; shot consent
  start $l -uiTestStrength; shot plan
  read "?[$l] Chạm tab Tiến bộ rồi bấm Enter "; shot gains
  # Nút "3D" chỉ có ở bản Debug: web không được cho thấy thứ bản phát hành không có.
  magick $T/set.png \( +clone -crop 8x130+880+650 +repage -resize 210x130\! \) -geometry +895+650 -composite $T/set.png
  for p in plan set done gains; do magick $T/$p.png -resize 800x $T/s.png; cwebp -quiet -q 86 $T/s.png -o $OUT/$l-$p.webp; done
  # Chỉ giữ tấm xin phép: mép trên là chỗ cột x=90 hết sáng khi đi từ dưới lên.
  y=$(magick $T/consent.png -crop 1x2400+90+0 +repage -colorspace gray -depth 8 gray:- | python3 -c "
import sys; b = sys.stdin.buffer.read(); y = 2390
while y and b[y] > 12: y -= 1
print(y - 11)")
  magick $T/consent.png -crop 1158x$((2591 - y))+24+$y +repage -resize 900x $T/s.png; cwebp -quiet -q 88 $T/s.png -o $OUT/$l-consent.webp
done
xcrun simctl status_bar $U clear
