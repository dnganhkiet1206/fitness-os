/**
 * App wording for medal and challenge text generated from RN `gamification-i18n.ts`. Shared by
 * `award-text/gen.mjs` and `challenge-text/gen.mjs`, so regenerating never brings the old words back.
 *
 * Chữ tiếng Việt của app (22/12): không lẫn "log", "protein", "calories", "PR" như bản RN; số viết dấu chấm.
 * Tiếng Việt và tiếng Tây Ban Nha viết hoa chữ đầu câu (04/11, #802).
 */
const VI = {
  '5x PR': '5 kỷ lục',
  'Đạt PR đầu tiên': 'Phá kỷ lục lần đầu',
  'Đạt 5 PR': 'Phá 5 kỷ lục',
  'Log 7/7': 'Ghi đủ 7/7',
  'Ghi log đầy đủ 7 ngày trong tuần': 'Ghi đủ cả 7 ngày trong tuần',
  'Protein Master': 'Bậc thầy đạm',
  'Hydro Pro': 'Không bao giờ khát',
};

/** Chữ đầu câu viết hoa; từ viết tắt hay có số ("PR", "10K") giữ nguyên. */
export const sentence = (s) =>
  s
    .split(' ')
    .map((w, i) => (i === 0 || /\d/.test(w) || w === w.toUpperCase() ? w : w.charAt(0).toLocaleLowerCase() + w.slice(1)))
    .join(' ');

const dots = (s) => s.replace(/(\d),(\d{3})\b/g, '$1.$2');

export const vi = (s) =>
  VI[s] ??
  dots(s)
    .replace(/^Ghi log /, 'Ghi nhật ký ')
    .replace(/\bcalories\b/g, 'calo')
    .replace(/\bprotein\b/g, 'đạm')
    .replace(/^Protein\b/, 'Đạm');
export const es = dots;
