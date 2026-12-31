#!/usr/bin/env node
/**
 * Nội dung 3D của app (`apps/ios/ASCND/Resources/ExerciseDemos`) đúng hợp đồng (20/11/2026).
 *
 * Kiệt 20/11: tách nội dung trong chế độ hướng dẫn 3D thành các tệp độc lập, để sửa một thứ
 * không phải xuất / render lại cả bài, và để sau này thêm nhiều nội dung cho người dùng.
 * Mỗi bài: `<bài>_demo.json` (lõi) + các khối `<bài>_tips.json`, `<bài>_tempo.json`,
 * `<bài>_mistakes.json`; `demo3d_index.json` giữ thứ tự và mã băm từng tệp. Sinh bởi
 * `artifacts/exercise-visual-system/pipeline/export_app_demos.py`; hình dạng từng tệp có JSON
 * Schema ở `artifacts/exercise-visual-system/schemas/` (bộ xuất kiểm bằng `jsonschema` khi có).
 *
 * Cổng này kiểm phần schema không bắt được, không cần gói ngoài:
 * - mục lục: mọi tệp có thật, mã băm khớp nội dung (sửa tay mà quên xuất lại thì đỏ),
 *   không có khối mồ côi;
 * - lõi: tệp 3D và poster có trong bundle, khối khai báo có thật, `schema` app đọc được;
 * - mẹo / lỗi sai: đủ en / es / vi, không chữ rỗng, số bước như nhau giữa các ngôn ngữ, mã không
 *   trùng, không trùng mã với chữ khung của app, chữ không còn nằm song song trong
 *   Localizable.xcstrings (một nguồn duy nhất);
 * - nhịp: pha hợp lệ, tăng dần, không chồng nhau, nằm trong clip, rep nào cũng có pha;
 * - lỗi sai: tệp chuyển động sai có trong bundle;
 * - nhân vật mới (27/12): `<bài>_guide.json` + `<bài>_figure.bin` đi cùng nhau, bài có trong mục
 *   lục, có dụng cụ và lưới người, đủ ba ngôn ngữ, góc nhìn / khớp / cơ là tên app biết.
 *
 *   node apps/ios/tools/demo3d-content.mjs
 *   node apps/ios/tools/demo3d-content.mjs --self-test   # từng dạng lỗi phải đỏ, bản thật phải xanh
 */
import { createHash } from 'node:crypto';
import { existsSync, mkdtempSync, readFileSync, readdirSync, rmSync, writeFileSync, copyFileSync } from 'node:fs';
import { tmpdir } from 'node:os';
import { join } from 'node:path';

const ROOT = new URL('../../..', import.meta.url).pathname;
const DIR = join(ROOT, 'apps/ios/ASCND/Resources/ExerciseDemos');
const XCSTRINGS = join(ROOT, 'apps/ios/ASCND/Resources/Localizable.xcstrings');
const LANGS = ['en', 'es', 'vi'];
const APP_SCHEMA = 1; // ExerciseDemoContent.schema
const MODULES = ['tips', 'tempo', 'mistakes'];
const KINDS = new Set(['ready', 'concentric', 'eccentric', 'top_hold', 'bottom_hold', 'rest']);
const ID = /^[a-z0-9_]+$/;
// Nhân vật mới: FigureGuide (FigurePack.swift) và export_app.py.
const VIEWS = new Set(['angle', 'front', 'side', 'back']);
// vùng cơ có trong figure_mesh.bin (sculpt.py + parts.py): gõ sai tên thì vùng đó lặng lẽ không sáng
const FIGURE_MUSCLES = new Set(['chest', 'chest_upper', 'chest_lower', 'delt_front', 'delt_side', 'delt_rear', 'traps', 'lats', 'rear_cuff', 'biceps', 'brachialis', 'triceps', 'forearms', 'abs', 'lower_back', 'glutes', 'quads', 'hams', 'adductors', 'calves']);
const FIGURE_JOINTS = new Set(['hip', 'knee', 'ankle', 'toe', 'low', 'mid', 'neck', 'shoulder', 'elbow', 'wrist', 'bar', 'tail', 'bar_axis', 'bar_palm']);
const OWNED = /^[a-z0-9_]+_(demo|tips|tempo|mistakes)\.json$/;
// Chữ khung của app dùng chung tiền tố với chữ từng mẹo / lỗi sai: mã nội dung không được trùng.
const RESERVED_TIP = new Set(['how', 'why', 'unverified']);
const RESERVED_MISTAKE = new Set(['badge', 'fixLabel', 'hide', 'short', 'show']);

const digest = (text) => createHash('sha256').update(text, 'utf8').digest('hex').slice(0, 16);
const isText = (s) => typeof s === 'string' && s.trim().length > 0;
const isVec3 = (v) => Array.isArray(v) && v.length === 3 && v.every(Number.isFinite);

/** Lỗi của thư mục `dir` (rỗng = đạt). `strings` = khoá của Localizable.xcstrings. */
export function check(dir, strings) {
  const errors = [];
  const bad = (file, msg) => errors.push(`${file}: ${msg}`);
  const read = (name) => {
    const path = join(dir, `${name}.json`);
    if (!existsSync(path)) return null;
    const text = readFileSync(path, 'utf8');
    try {
      return { text, data: JSON.parse(text) };
    } catch (e) {
      bad(`${name}.json`, `không đọc được JSON (${e.message})`);
      return null;
    }
  };
  const has = (name, ext) => existsSync(join(dir, `${name}.${ext}`));

  const index = read('demo3d_index');
  if (!index) return [`demo3d_index.json: thiếu`];
  const { schema, demos, files } = index.data;
  if (schema !== 2) bad('demo3d_index.json', `schema ${schema}, cần 2`);
  if (!Array.isArray(demos) || demos.length === 0) return [...errors, 'demo3d_index.json: không có bài nào'];
  if (new Set(demos).size !== demos.length) bad('demo3d_index.json', 'bài trùng trong `demos`');
  const listed = files && typeof files === 'object' ? files : {};

  // Mã băm khớp nội dung; mọi tệp của bộ xuất đều có trong mục lục.
  for (const [name, hash] of Object.entries(listed)) {
    const f = read(name);
    if (!f) bad('demo3d_index.json', `liệt kê ${name}.json nhưng không có tệp`);
    else if (digest(f.text) !== hash) bad(`${name}.json`, 'nội dung khác mã băm trong mục lục — chạy lại export_app_demos.py');
  }
  for (const file of readdirSync(dir).filter((f) => OWNED.test(f))) {
    if (!(file.replace(/\.json$/, '') in listed)) bad(file, 'tệp mồ côi: không có trong mục lục');
  }

  for (const id of demos) {
    if (!ID.test(id)) bad('demo3d_index.json', `mã bài lạ "${id}"`);
    const core = read(`${id}_demo`);
    if (!core) {
      bad(`${id}_demo.json`, 'thiếu');
      continue;
    }
    const d = core.data;
    const at = `${id}_demo.json`;
    if (d.schema !== APP_SCHEMA) bad(at, `schema ${d.schema}, app đọc ${APP_SCHEMA}`);
    if (d.id !== id) bad(at, `id "${d.id}" khác tên tệp`);
    if (!Array.isArray(d.aliases) || !d.aliases.length || !d.aliases.every(isText)) bad(at, 'thiếu tên gọi (aliases)');
    // app tra bài theo aliases (ExerciseDemo3D.demo(for:)): thiếu tên chuẩn thì lùi về màn cũ
    else if (!d.aliases.includes(String(d.title).toLowerCase().trim().split(/\s+/).join(' '))) bad(at, `tên chuẩn "${d.title}" không có trong aliases`);
    const model = d.motion ?? d.usdz;
    // bài chỉ có trên nhân vật mới: thay tệp USDZ bằng <id>_figure.bin (+ hướng dẫn, kiểm ở dưới)
    if (model == null ? !has(`${id}_figure`, 'bin') : !isText(model) || !has(model, 'usdz')) bad(at, `tệp 3D ${model}.usdz không có trong bundle`);
    if (!isText(d.poster) || !has(d.poster, 'jpg')) bad(at, `poster ${d.poster}.jpg không có trong bundle`);
    for (const l of d.legend ?? []) {
      for (const k of [l.name_key, l.role_key]) if (!strings.has(k)) bad(at, `tên cơ ${k} không có trong Localizable.xcstrings`);
    }
    const modules = d.modules ?? {};
    for (const [kind, name] of Object.entries(modules)) {
      if (!MODULES.includes(kind)) bad(at, `khối lạ "${kind}"`);
      else if (name !== `${id}_${kind}`) bad(at, `khối ${kind} trỏ "${name}", cần "${id}_${kind}"`);
      else if (!(name in listed)) bad(at, `khối ${kind}: ${name}.json không có trong mục lục`);
    }
    for (const kind of MODULES) {
      if (!modules[kind] && `${id}_${kind}` in listed) bad(at, `có ${id}_${kind}.json mà lõi không khai báo`);
    }
    const mod = (kind) => (modules[kind] ? read(modules[kind]) : null);

    const tips = mod('tips');
    if (tips) checkTips(tips.data, id, strings, (m) => bad(`${id}_tips.json`, m));
    const tempo = mod('tempo');
    if (tempo) checkTempo(tempo.data, id, (m) => bad(`${id}_tempo.json`, m));
    const mistakes = mod('mistakes');
    if (mistakes) checkMistakes(mistakes.data, id, strings, has, (m) => bad(`${id}_mistakes.json`, m));
  }
  for (const file of readdirSync(dir)) {
    const [, id, kind] = /^([a-z0-9_]+)_(guide\.json|figure\.bin)$/.exec(file) ?? [];
    if (!id) continue;
    if (!demos.includes(id)) bad(file, `bài "${id}" không có trong mục lục`);
    if (kind === 'figure.bin') {
      if (!has(`${id}_guide`, 'json')) bad(file, `thiếu ${id}_guide.json đi cùng`);
      continue;
    }
    if (!has(`${id}_figure`, 'bin')) bad(file, `thiếu ${id}_figure.bin đi cùng`);
    if (!has('figure_mesh', 'bin')) bad(file, 'thiếu figure_mesh.bin');
    const g = read(`${id}_guide`);
    if (g) checkGuide(g.data, has, (m) => bad(file, m));
  }
  return errors;
}

function checkGuide(data, has, bad) {
  if (data.schema !== APP_SCHEMA) bad(`schema ${data.schema}, app đọc ${APP_SCHEMA}`);
  if (!Array.isArray(data.primary) || !data.primary.length || !data.primary.every(isText)) bad('thiếu cơ chính (primary)');
  if (!Array.isArray(data.secondary) || !data.secondary.every(isText)) bad('thiếu cơ phụ (secondary)');
  for (const m of [...(data.primary ?? []), ...(data.secondary ?? [])]) if (!FIGURE_MUSCLES.has(m)) bad(`vùng cơ "${m}" không có trên nhân vật`);
  if (data.shadow !== undefined && !(Array.isArray(data.shadow) && data.shadow.length === 2 && data.shadow.every((x) => x > 0))) bad('shadow phải là 2 số dương');
  if (data.rise !== undefined && !(data.rise > 0 && data.rise < 0.4)) bad(`rise = ${data.rise} lạ (phần chiều cao màn)`);
  if (data.contacts !== undefined && !(Array.isArray(data.contacts) && data.contacts.every((c) => Array.isArray(c) && c.length === 4 && c.every(Number.isFinite) && c[2] > 0 && c[3] > 0))) bad('contacts: mỗi chỗ chạm là [x, z, rộng, dài]');
  if (data.equipment != null && (!isText(data.equipment) || !has(`equipment_${data.equipment}`, 'usdz'))) bad(`dụng cụ equipment_${data.equipment}.usdz không có trong bundle`);
  if (data.band !== undefined && (data.band !== true || data.equipment != null)) bad('band chỉ nhận true và không đi cùng equipment');
  if (data.pair !== undefined && (data.pair !== true || data.equipment == null)) bad('pair chỉ nhận true và phải có equipment');
  if (data.stand != null && (!isText(data.stand) || !has(`equipment_${data.stand}`, 'usdz'))) bad(`vật đứng yên equipment_${data.stand}.usdz không có trong bundle`);
  if (data.cable !== undefined) {
    const c = data.cable ?? {};
    if (data.equipment == null || data.pair !== undefined) bad('cable phải có equipment (thanh kéo) và không đi cùng pair');
    for (const k of ['tower', 'load']) if (!isText(c[k]) || !has(`equipment_${c[k]}`, 'usdz')) bad(`máy cáp: equipment_${c[k]}.usdz không có trong bundle`);
    for (const k of ['pulley', 'drop', 'hook']) if (!isVec3(c[k])) bad(`máy cáp: ${k} phải là 3 số`);
    if (c.at !== undefined && !isVec3(c.at)) bad('máy cáp: at phải là 3 số');
    if (!(c.top > 0 && c.top < 2.5)) bad(`máy cáp: top = ${c.top} lạ (mét)`);
  }
  if (data.center !== undefined && !(Math.abs(data.center) < 2)) bad(`center = ${data.center} lạ (mét)`);
  if (data.yaw !== undefined && !(Math.abs(data.yaw) <= 180)) bad(`yaw = ${data.yaw} lạ (độ)`);
  for (const [v, h] of Object.entries(data.heights ?? {})) if (!VIEWS.has(v) || !(h > 0)) bad(`heights: "${v}" = ${h} lạ`);
  if (!Array.isArray(data.steps) || !data.steps.length) return bad('không có bước nào');
  const ids = new Set();
  for (const s of data.steps) {
    if (s.focus !== undefined && !(s.focus > 0 && s.focus < 2)) bad(`bước ${s.id}: focus = ${s.focus} lạ (mét)`);
    const where = `bước "${s.id}"`;
    if (!ID.test(s.id ?? '') || ids.has(s.id)) bad(`${where}: mã lạ hoặc trùng`);
    ids.add(s.id);
    if (!VIEWS.has(s.view)) bad(`${where}: góc nhìn "${s.view}" lạ`);
    if (!(s.height > 0)) bad(`${where}: height phải > 0`);
    checkText(s.text, ['title', 'body'], where, bad);
    if (!Array.isArray(s.lines)) bad(`${where}: thiếu lines`);
    for (const l of s.lines ?? []) {
      if (!['solid', 'dotted'].includes(l.style)) bad(`${where}: kiểu đường "${l.style}" lạ`);
      for (const p of [l.from, l.to]) {
        if (p?.joint != null ? !FIGURE_JOINTS.has(p.joint) : !isVec3(p?.at)) bad(`${where}: điểm nối "${p?.joint ?? p?.at}" lạ`);
      }
    }
  }
}

function header(data, id, bad) {
  if (data.schema !== APP_SCHEMA) bad(`schema ${data.schema}, app đọc ${APP_SCHEMA} (app sẽ ẩn khối này)`);
  if (data.exercise !== id) bad(`exercise "${data.exercise}" khác bài "${id}"`);
}

/** Đủ ba ngôn ngữ, mỗi trường chữ không rỗng; mảng (các bước) cùng độ dài ở mọi ngôn ngữ. */
function checkText(text, fields, where, bad) {
  if (!text || typeof text !== 'object') return bad(`${where}: thiếu chữ`);
  const langs = Object.keys(text).sort();
  if (langs.join() !== [...LANGS].sort().join()) bad(`${where}: ngôn ngữ ${langs.join('/')} — cần ${LANGS.join('/')}`);
  const steps = new Set();
  for (const lang of LANGS) {
    const t = text[lang];
    if (!t) continue;
    for (const f of fields) {
      const v = t[f];
      if (Array.isArray(v)) {
        if (!v.length || !v.every(isText)) bad(`${where}/${lang}: "${f}" rỗng`);
        steps.add(v.length);
      } else if (!isText(v)) bad(`${where}/${lang}: thiếu "${f}"`);
    }
  }
  if (steps.size > 1) bad(`${where}: số bước khác nhau giữa các ngôn ngữ`);
}

function checkTips(data, id, strings, bad) {
  header(data, id, bad);
  if (!Array.isArray(data.tips) || !data.tips.length) return bad('không có mẹo');
  const ids = new Set();
  for (const t of data.tips) {
    if (!ID.test(t.id ?? '')) bad(`mã mẹo lạ "${t.id}"`);
    if (ids.has(t.id)) bad(`mẹo "${t.id}" trùng`);
    ids.add(t.id);
    if (RESERVED_TIP.has(t.id)) bad(`mẹo "${t.id}" trùng chữ khung eg.demo3d.tip.${t.id} của app`);
    if (!isVec3(t.anchor)) bad(`mẹo "${t.id}": anchor phải là 3 số`);
    if ((t.joint == null) !== (t.offset == null)) bad(`mẹo "${t.id}": joint và offset đi cùng nhau`);
    if (t.offset != null && !isVec3(t.offset)) bad(`mẹo "${t.id}": offset phải là 3 số`);
    checkText(t.text, ['title', 'body', 'how', 'why', 'avoid'], `mẹo "${t.id}"`, bad);
    if (strings.has(`eg.demo3d.tip.${t.id}`)) bad(`chữ mẹo "${t.id}" còn trong Localizable.xcstrings — một nguồn thôi`);
  }
}

function checkTempo(data, id, bad) {
  header(data, id, bad);
  const { duration_ms: dur, reps, phases } = data;
  if (!(dur > 0)) bad('duration_ms phải > 0');
  if (!Number.isInteger(reps) || reps < 1) bad('reps phải ≥ 1');
  if (!Array.isArray(phases) || !phases.length) return bad('không có pha');
  let last = -Infinity;
  const repsSeen = new Set();
  for (const [i, p] of phases.entries()) {
    const where = `pha ${i}`;
    if (!KINDS.has(p.kind)) bad(`${where}: kiểu "${p.kind}" lạ`);
    if (!(p.start_ms < p.end_ms)) bad(`${where}: bắt đầu ${p.start_ms} không trước kết thúc ${p.end_ms}`);
    if (p.start_ms < last) bad(`${where}: chồng lên / lùi so với pha trước`);
    if (p.end_ms > dur + 1) bad(`${where}: vượt quá clip (${p.end_ms} > ${dur})`);
    if (!(p.rep >= 1 && p.rep <= reps)) bad(`${where}: rep ${p.rep} ngoài 1…${reps}`);
    repsSeen.add(p.rep);
    last = p.end_ms;
  }
  for (let r = 1; r <= reps; r++) if (!repsSeen.has(r)) bad(`rep ${r} không có pha nào`);
}

function checkMistakes(data, id, strings, has, bad) {
  header(data, id, bad);
  if (!Array.isArray(data.mistakes) || !data.mistakes.length) return bad('không có lỗi sai');
  const ids = new Set();
  for (const m of data.mistakes) {
    if (!ID.test(m.id ?? '')) bad(`mã lỗi sai lạ "${m.id}"`);
    if (ids.has(m.id)) bad(`lỗi sai "${m.id}" trùng`);
    ids.add(m.id);
    if (RESERVED_MISTAKE.has(m.id)) bad(`lỗi sai "${m.id}" trùng chữ khung của app`);
    if (!isText(m.motion) || !has(m.motion, 'usdz')) bad(`lỗi sai "${m.id}": ${m.motion}.usdz không có trong bundle`);
    if (!Array.isArray(m.joints) || !m.joints.length || !m.joints.every(isText)) bad(`lỗi sai "${m.id}": thiếu khớp làm sai`);
    checkText(m.text, ['title', 'body', 'fix'], `lỗi sai "${m.id}"`, bad);
    if (strings.has(`eg.demo3d.mistake.${m.id}`)) bad(`chữ lỗi sai "${m.id}" còn trong Localizable.xcstrings — một nguồn thôi`);
  }
}

function stringKeys() {
  return new Set(Object.keys(JSON.parse(readFileSync(XCSTRINGS, 'utf8')).strings));
}

// ---------------------------------------------------------------------------------------------
// --self-test: bản thật (chép sang thư mục tạm, tệp 3D thay bằng tệp rỗng cùng tên) phải xanh;
// mỗi dạng lỗi dưới đây phải đỏ, đúng câu báo.

function fixture() {
  const dir = mkdtempSync(join(tmpdir(), 'demo3d-'));
  for (const f of readdirSync(DIR)) {
    if (f.endsWith('.json')) copyFileSync(join(DIR, f), join(dir, f));
    else writeFileSync(join(dir, f), ''); // chỉ cần tên có mặt
  }
  return dir;
}

const json = (dir, name) => JSON.parse(readFileSync(join(dir, `${name}.json`), 'utf8'));
const dump = (data) => JSON.stringify(data, null, 2) + '\n';
/** Ghi lại một tệp và cập nhật mã băm (lỗi nằm trong nội dung, không phải ở mục lục). */
function rewrite(dir, name, data, { rehash = true } = {}) {
  writeFileSync(join(dir, `${name}.json`), dump(data));
  if (!rehash) return;
  const index = json(dir, 'demo3d_index');
  index.files[name] = digest(dump(data));
  writeFileSync(join(dir, 'demo3d_index.json'), dump(index));
}
function firstWith(dir, kind) {
  const index = json(dir, 'demo3d_index');
  for (const id of index.demos) if (json(dir, `${id}_demo`).modules?.[kind]) return id;
  throw new Error(`không bài nào có khối ${kind}`);
}

const guided = (dir) => readdirSync(dir).find((f) => f.endsWith('_guide.json')).replace('_guide.json', '');

const CASES = [
  ['mẹo thiếu tiếng Việt', 'ngôn ngữ', (dir) => {
    const id = firstWith(dir, 'tips'); const f = json(dir, `${id}_tips`);
    delete f.tips[0].text.vi; rewrite(dir, `${id}_tips`, f);
  }],
  ['mẹo chữ rỗng', 'thiếu "why"', (dir) => {
    const id = firstWith(dir, 'tips'); const f = json(dir, `${id}_tips`);
    f.tips[0].text.es.why = '  '; rewrite(dir, `${id}_tips`, f);
  }],
  ['số bước lệch giữa ngôn ngữ', 'số bước khác nhau', (dir) => {
    const id = firstWith(dir, 'tips'); const f = json(dir, `${id}_tips`);
    f.tips[0].text.vi.how.push('bước thừa'); rewrite(dir, `${id}_tips`, f);
  }],
  ['mẹo trùng mã', 'trùng', (dir) => {
    const id = firstWith(dir, 'tips'); const f = json(dir, `${id}_tips`);
    f.tips.push(f.tips[0]); rewrite(dir, `${id}_tips`, f);
  }],
  ['mẹo trùng chữ khung', 'chữ khung', (dir) => {
    const id = firstWith(dir, 'tips'); const f = json(dir, `${id}_tips`);
    f.tips[0].id = 'why'; rewrite(dir, `${id}_tips`, f);
  }],
  ['nhịp lùi', 'lùi', (dir) => {
    const id = firstWith(dir, 'tempo'); const f = json(dir, `${id}_tempo`);
    [f.phases[0], f.phases[1]] = [f.phases[1], f.phases[0]]; rewrite(dir, `${id}_tempo`, f);
  }],
  ['nhịp vượt clip', 'vượt quá clip', (dir) => {
    const id = firstWith(dir, 'tempo'); const f = json(dir, `${id}_tempo`);
    f.phases.at(-1).end_ms = f.duration_ms + 5000; rewrite(dir, `${id}_tempo`, f);
  }],
  ['lỗi sai thiếu clip', 'không có trong bundle', (dir) => {
    const id = firstWith(dir, 'mistakes'); const f = json(dir, `${id}_mistakes`);
    f.mistakes[0].motion = 'khong_co_motion'; rewrite(dir, `${id}_mistakes`, f);
  }],
  ['schema mới hơn app', 'app đọc 1', (dir) => {
    const id = firstWith(dir, 'tips'); const f = json(dir, `${id}_tips`);
    f.schema = 2; rewrite(dir, `${id}_tips`, f);
  }],
  ['sửa tay quên xuất lại', 'mã băm', (dir) => {
    const id = firstWith(dir, 'tempo'); const f = json(dir, `${id}_tempo`);
    f.phases[0].breath = 'hold'; rewrite(dir, `${id}_tempo`, f, { rehash: false });
  }],
  ['khối mồ côi', 'mồ côi', (dir) => {
    writeFileSync(join(dir, 'bai_moi_tips.json'), '{}\n');
  }],
  ['lõi khai báo khối không có tệp', 'không có trong mục lục', (dir) => {
    const id = firstWith(dir, 'tempo'); const d = json(dir, `${id}_demo`);
    d.modules.tips = `${id}_tips`; rewrite(dir, `${id}_demo`, d);
  }],
  ['thiếu tệp 3D', '.usdz không có trong bundle', (dir) => {
    const id = firstWith(dir, 'tempo'); const d = json(dir, `${id}_demo`);
    rmSync(join(dir, `${d.motion ?? d.usdz}.usdz`));
  }],
  ['nhân vật mới thiếu tệp chuyển động', '_figure.bin đi cùng', (dir) => rmSync(join(dir, `${guided(dir)}_figure.bin`))],
  ['hướng dẫn mới thiếu tiếng Việt', 'ngôn ngữ', (dir) => {
    const name = `${guided(dir)}_guide`; const f = json(dir, name);
    delete f.steps[0].text.vi; writeFileSync(join(dir, `${name}.json`), dump(f));
  }],
  ['ghế đứng yên không có tệp', 'vật đứng yên', (dir) => {
    const name = `${guided(dir)}_guide`; const f = json(dir, name);
    f.stand = 'khong_co'; writeFileSync(join(dir, `${name}.json`), dump(f));
  }],
  ['tên chuẩn thiếu trong tên gọi', 'tên chuẩn', (dir) => {
    const name = `${guided(dir)}_demo`; const f = json(dir, name);
    f.aliases = ['ten khac']; writeFileSync(join(dir, `${name}.json`), dump(f));
  }],
  ['tên cơ app không biết', 'tên cơ', (dir) => {
    const name = `${guided(dir)}_demo`; const f = json(dir, name);
    f.legend[0].name_key = 'eg.demo3d.legend.khongCo'; writeFileSync(join(dir, `${name}.json`), dump(f));
  }],
  ['vùng cơ gõ sai tên', 'vùng cơ', (dir) => {
    const name = `${guided(dir)}_guide`; const f = json(dir, name);
    f.secondary = ['low_back']; writeFileSync(join(dir, `${name}.json`), dump(f));
  }],
  ['góc chéo riêng sai đơn vị', 'yaw = ', (dir) => {
    const name = `${guided(dir)}_guide`; const f = json(dir, name);
    f.yaw = 400; writeFileSync(join(dir, `${name}.json`), dump(f));
  }],
  ['máy cáp thiếu tệp', 'máy cáp', (dir) => {
    const name = `${guided(dir)}_guide`; const f = json(dir, name);
    f.equipment = 'barbell_60kg'; f.cable = { tower: 'khong_co', load: 'khong_co', pulley: [0, 2, 0], drop: [0, 2, 1], hook: [0, 0, 0], top: 0.5 };
    delete f.pair; writeFileSync(join(dir, `${name}.json`), dump(f));
  }],
  ['đường kẻ nối khớp không có', 'điểm nối', (dir) => {
    const name = `${guided(dir)}_guide`; const f = json(dir, name);
    f.steps.find((s) => s.lines.length).lines[0].from = { joint: 'khong_co' }; writeFileSync(join(dir, `${name}.json`), dump(f));
  }],
];

function selfTest() {
  const strings = stringKeys();
  let failed = 0;
  const clean = fixture();
  const base = check(clean, strings);
  rmSync(clean, { recursive: true });
  if (base.length) {
    console.error('✗ bản thật (đã chép) phải xanh:\n  ' + base.join('\n  '));
    failed++;
  } else console.log('✓ bản thật xanh');
  for (const [name, expect, mutate] of CASES) {
    const dir = fixture();
    mutate(dir);
    const errs = check(dir, strings);
    rmSync(dir, { recursive: true });
    if (errs.some((e) => e.includes(expect))) console.log(`✓ ${name} → đỏ`);
    else {
      console.error(`✗ ${name}: cần báo "${expect}", được: ${errs.join(' | ') || '(xanh)'}`);
      failed++;
    }
  }
  // Chữ còn song song trong xcstrings: dùng một khoá giả lập.
  const dir = fixture();
  const id = firstWith(dir, 'tips');
  const tipId = json(dir, `${id}_tips`).tips[0].id;
  const errs = check(dir, new Set([...strings, `eg.demo3d.tip.${tipId}`]));
  rmSync(dir, { recursive: true });
  if (errs.some((e) => e.includes('một nguồn thôi'))) console.log('✓ chữ còn trong xcstrings → đỏ');
  else {
    console.error('✗ chữ còn trong xcstrings phải đỏ');
    failed++;
  }
  if (failed) process.exit(1);
  console.log(`demo3d-content --self-test: ${CASES.length + 2} ca đúng`);
}

if (process.argv.includes('--self-test')) selfTest();
else {
  const errors = check(DIR, stringKeys());
  if (errors.length) {
    console.error(`demo3d-content: ${errors.length} lỗi\n  ` + errors.join('\n  '));
    process.exit(1);
  }
  const index = JSON.parse(readFileSync(join(DIR, 'demo3d_index.json'), 'utf8'));
  console.log(`demo3d-content: ${index.demos.length} bài, ${Object.keys(index.files).length} tệp, đúng hợp đồng`);
}
