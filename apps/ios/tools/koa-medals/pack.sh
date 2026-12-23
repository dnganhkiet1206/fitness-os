#!/bin/zsh
# Packs struck PNGs into the app as HEIC with alpha, plus the 3D solids. pack.sh <folder of PNGs> [folder of solids]
#
# Đóng ảnh đã đúc vào kho ảnh của app: huy chương `medal_<khoá>`, ghim hạng `rank_<hạng>`.
set -e
out=${0:A:h}/../../ASCND/Resources/Assets.xcassets/Medals
mkdir -p $out
print '{\n  "info" : {\n    "author" : "xcode",\n    "version" : 1\n  }\n}' > $out/Contents.json
for f in $1/*.png; do
  k=${f:t:r}; [[ $k == rank_* ]] || k=medal_$k
  d=$out/$k.imageset; mkdir -p $d
  sips -s format heic -s formatOptions 84 $f --out $d/$k.heic >/dev/null
  print '{\n  "images" : [\n    {\n      "filename" : "'$k'.heic",\n      "idiom" : "universal"\n    }\n  ],\n  "info" : {\n    "author" : "xcode",\n    "version" : 1\n  }\n}' > $d/Contents.json
done
# Tham số thứ hai (nếu có) là thư mục ra của solid.py: khối và ảnh bề mặt cho màn xem 3D.
[[ -z $2 ]] && exit 0
solids=${0:A:h}/../../ASCND/Resources/MedalSolids
mkdir -p $solids; cp $2/*.medalsolid $solids/
for f in $2/*.png; do
  q=74; [[ $f == *_normal.png ]] && q=80
  sips -s format heic -s formatOptions $q $f --out $solids/${f:t:r}.heic >/dev/null
done
