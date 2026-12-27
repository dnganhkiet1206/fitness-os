#!/bin/zsh
# Chụp lại màn hình app cho web bằng backend giả của bản Debug: src/img/app/{vi,en,es}-{today,meal,consent}.webp.
# Cần: bản Debug đã cài trên simulator đang mở (UDID ở tham số 1, iPhone 17 / 17 Pro), magick, cwebp.
# Làm tay một lần trước khi chạy: đóng thẻ "Bắt đầu với ASCND" và trả lời hộp thoại "Mở trong ASCND Dev?".
# Bữa ăn: sau mỗi lần app mở lại, chạm "Ăn như hôm qua" rồi bấm Enter ở đây.
set -e
U=$1; B=com.ascnd.fitnessos.dev; OUT=${0:a:h}/../src/img/app; T=$(mktemp -d); trap "rm -rf $T" EXIT
[[ -n $U ]] || { echo "Dùng: capture-app-screens.sh <UDID>"; exit 1 }
xcrun simctl status_bar $U override --time 9:41 --batteryState charged --batteryLevel 100 --wifiBars 3 --cellularMode notSupported
start() { xcrun simctl launch --terminate-running-process $U $B -uiTestFakeBackend -uiTestLight -AppleLanguages "($1)" -AppleLocale $1 ${@:2} >/dev/null; sleep 7 }
shot() { xcrun simctl io $U screenshot $T/$1.png >/dev/null 2>&1 }
for l in vi en es; do
  start $l; shot today; xcrun simctl openurl $U ascnd:///nutrition
  read "?[$l] Chạm 'Ăn như hôm qua', đợi hết thông báo rồi bấm Enter "; shot meal
  start $l -uiTestAskAI; xcrun simctl openurl $U ascnd:///scan-food; sleep 5; shot consent
  for p in today meal; do magick $T/$p.png -resize 780x $T/s.png; cwebp -quiet -q 84 $T/s.png -o $OUT/$l-$p.webp; done
  # Chỉ giữ tấm xin phép: mép trên là chỗ cột x=60 hết sáng khi đi từ dưới lên.
  y=$(magick $T/consent.png -crop 1x2230+60+0 +repage -colorspace gray -depth 8 gray:- | python3 -c "
import sys; b = sys.stdin.buffer.read(); y = 2229
while y and b[y] > 90: y -= 1
print(y + 1 - 17)")
  magick $T/consent.png -crop 1158x$((2591 - y))+24+$y +repage -resize 900x $T/s.png; cwebp -quiet -q 88 $T/s.png -o $OUT/$l-consent.webp
done
xcrun simctl status_bar $U clear
