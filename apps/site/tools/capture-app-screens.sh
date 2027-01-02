#!/bin/zsh
# Chụp lại tấm "Bật tính năng AI?" cho web bằng backend giả của bản Debug, giao diện tối: src/img/app/{vi,en,es}-consent.webp.
# Các màn khác trên trang chủ không còn là ảnh: src/demo.js vẽ bằng HTML (01/01/2027).
# Cần: bản Debug đã cài trên simulator đang mở (UDID ở tham số 1, iPhone 17 / 17 Pro), magick, cwebp.
set -e
U=$1; B=com.ascnd.fitnessos.dev; OUT=${0:a:h}/../src/img/app; T=$(mktemp -d); trap "rm -rf $T" EXIT
[[ -n $U ]] || { echo "Dùng: capture-app-screens.sh <UDID>"; exit 1 }
xcrun simctl status_bar $U override --time 9:41 --batteryState charged --batteryLevel 100 --wifiBars 3 --cellularMode notSupported
start() { xcrun simctl launch --terminate-running-process $U $B -uiTestFakeBackend -uiTestDark -lab.showsLab NO -AppleLanguages "($1)" -AppleLocale $1 ${@:2} >/dev/null; sleep 7 }
shot() { xcrun simctl io $U screenshot $T/$1.png >/dev/null 2>&1 }
for l in vi en es; do
  start $l -uiTestAskAI; xcrun simctl openurl $U ascnd:///scan-food; sleep 5; shot consent
  # Chỉ giữ tấm xin phép: mép trên là chỗ cột x=90 hết sáng khi đi từ dưới lên.
  y=$(magick $T/consent.png -crop 1x2400+90+0 +repage -colorspace gray -depth 8 gray:- | python3 -c "
import sys; b = sys.stdin.buffer.read(); y = 2390
while y and b[y] > 12: y -= 1
print(y - 11)")
  magick $T/consent.png -crop 1158x$((2591 - y))+24+$y +repage -resize 900x $T/s.png; cwebp -quiet -q 88 $T/s.png -o $OUT/$l-consent.webp
done
xcrun simctl status_bar $U clear
