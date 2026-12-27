#!/bin/zsh
# Xuất tranh phòng và Koa của app thành ảnh cho web: src/img/scene/*.webp. Không vẽ lại gì: tranh lấy thẳng từ ASCNDCore,
# nên đổi tranh trong app thì chạy lại tệp này là web theo. Cần: resvg, cwebp, magick (Homebrew).
set -e
SITE=${0:a:h}/..; KIT=$SITE/../ios/Packages/ASCNDKit; OUT=$SITE/src/img/scene; T=$(mktemp -d)
TEST=$KIT/Tests/ASCNDCoreTests/RoomArtExport.swift
cp $SITE/tools/RoomArtExport.swift.txt $TEST; trap "rm -f $TEST; rm -rf $T" EXIT
(cd $KIT && ROOM_ART=$T swift test --filter exportRoomArt 2>&1 | grep -E "error:|✘|Test run with")
cd $T; mkdir -p $OUT
ls *.svg | sed 's/.svg$//' | xargs -P 6 -I{} sh -c 'case {} in koa*|rank*) w=720;; *stage) w=1400;; *) w=2800;; esac; resvg -w $w {}.svg {}.png 2>/dev/null'
# Thành phố của phần mở đầu: trời và nhà tách lớp để tiêu đề lặn sau các toà nhà. Cắt ở chân sương.
for t in day night; do
  magick rooftop-$t-sky.png -crop 2800x1160+0+0 +repage sky-$t.png; magick rooftop-$t-city.png -crop 2800x1160+0+0 +repage city-$t.png
  cwebp -quiet -q 82 sky-$t.png -o $OUT/sky-$t.webp; cwebp -quiet -q 80 -alpha_q 90 city-$t.png -o $OUT/city-$t.webp
  cwebp -quiet -q 86 rooftop-$t-stage.png -o $OUT/stage-$t.webp
done
# Ba căn phòng, mỗi phòng một ảnh phẳng ngày và đêm.
for s in gym cabin rooftop; do for t in day night; do n=$s-$t; (
  a=(); for l in sky city wall floor sides props cone lamp; do a+=($n-$l.png); done
  magick $a[1] ${=$(printf '%s -composite ' ${a[2,-1]})} -crop 2800x1660+0+30 +repage -resize 2200x room.$n.png; cwebp -quiet -q 80 room.$n.png -o $OUT/room-$n.webp ) &
done; wait; done
for f in koa-*.png rank-*.png; do cwebp -quiet -q 86 -alpha_q 95 $f -o $OUT/${f:r}.webp; done
ls -la $OUT | awk '{print $5, $9}'; du -sh $OUT
