#!/bin/zsh
# Quay lại bốn cảnh của trang chủ từ Motion Kit: rep squat (khổ ngang, khổ dọc) và bài đẩy vai xoay một vòng, iPhone xoay ra mặt trước.
# Ra src/img/film/{wide,tall,turn,phone}/NNN.webp và ba lớp đèn left / right / top. Cần Blender, cwebp. Khoảng 6 phút.
# render-film.sh wide : chỉ quay một cảnh.
set -e
SITE=${0:a:h}/..; A=$SITE/../../artifacts/exercise-visual-system; BLENDER=${BLENDER:-/Applications/Blender.app/Contents/MacOS/Blender}
(( $# )) || set -- wide tall turn phone
for c in $@; do
  T=$(mktemp -d); blend=$A/back-squat/back_squat_master.blend; [[ $c == turn ]] && blend=$A/dumbbell-shoulder-press/dumbbell_shoulder_press_master.blend
  scene=(-b $blend --python $SITE/tools/film/film.py); [[ $c == phone ]] && scene=(-b --python $SITE/tools/film/phone.py)
  $BLENDER $scene -- $T $SITE/tools/film/$c.json 2>&1 | grep -E "Error|Traceback" && exit 1
  out=$SITE/src/img/film/$c; rm -rf $out; mkdir -p $out
  ls $T/*.png | xargs -P 4 -I{} sh -c 'cwebp -quiet -q 62 -m 6 -sharp_yuv "$1" -o "$2/$(basename "$1" .png).webp"' _ {} $out
  [[ -f $T/quad.json ]] && cp $T/quad.json $out/
  rm -rf $T; echo "$c: $(ls $out | wc -l) khung, $(du -sh $out | cut -f1)"
done
