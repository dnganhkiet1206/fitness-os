#!/bin/zsh
# Xuất Koa của app thành ảnh cho web: src/img/scene/koa-*.webp và src/img/film/koa/. Không vẽ lại gì: lấy thẳng từ ASCNDCore,
# nên đổi Koa trong app thì chạy lại tệp này là web theo. Cần: resvg, magick, cwebp (Homebrew).
set -e; setopt null_glob
SITE=${0:a:h}/..; KIT=$SITE/../ios/Packages/ASCNDKit; T=$(mktemp -d)
TEST=$KIT/Tests/ASCNDCoreTests/KoaExport.swift
cp $SITE/tools/KoaExport.swift.txt $TEST; trap "rm -f $TEST; rm -rf $T" EXIT
(cd $KIT && KOA_ART=$T swift test --filter exportKoa 2>&1 | grep -E "error:|✘|Test run with")
cook() { resvg -w 1200 $1 ${1:r}.png 2>/dev/null }
for f in $T/koa-*.svg; do resvg -w 720 $f ${f:r}.png 2>/dev/null; cwebp -quiet -q 86 -alpha_q 95 ${f:r}.png -o $SITE/src/img/$([[ $f == *koa-rest-* ]] && echo demo || echo scene)/${f:t:r}.webp; done
# Koa gánh tạ: ghép đòn tạ, thân, hai tay rồi phủ đèn lên đúng phần có hình.
cook $T/beams.svg; mkdir -p $SITE/src/img/film/koa; rm -f $SITE/src/img/film/koa/*.webp(N)
# Viền sáng: phần thân mà bóng của chính nó, xê đi một chút, không che tới. Trái cam, phải trắng ấm, như cảnh squat mở đầu.
lit() { local a=$1 o=$2
  magick $a -alpha extract -alpha off $o-m.png
  glow() { magick \( $o-m.png -virtual-pixel black -distort SRT "0,0 1 0 $1" -negate -blur 0x$2 \) $o-m.png -compose Multiply -composite -level $3 -fill $4 -tint 0 \( +clone -fill $4 -colorize 100 \) -compose Multiply -composite $o-$5.png }
  glow 12,5 13 '14%,72%' '#ff7a26' l; glow -9,5 11 '22%,85%' '#ffd9b8' r
  magick \( $a -alpha off \) $o-l.png -compose Screen -composite $o-r.png -compose Screen -composite $o-m.png -alpha off -compose CopyOpacity -composite $o.png }
one() { local q=$T/squat-$1; for p in a b c; do cook $q-$p.svg; done
  for p in b c; do magick $q-$p.png $T/beams.png -compose Atop -composite $q-$p-dim.png; lit $q-$p-dim.png $q-$p-lit; done
  magick $q-a.png $q-b-lit.png -composite $q-c-lit.png -composite $q.png
  cwebp -quiet -q 80 -alpha_q 90 $q.png -o $SITE/src/img/film/koa/0$1.webp }
for n in ${(z)KOA_FRAMES:-$(echo {00..20})}; do one $n & (( n % 5 == 4 )) && wait; done; wait
