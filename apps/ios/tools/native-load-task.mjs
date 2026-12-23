#!/usr/bin/env node
/**
 * Trang đọc dữ liệu bằng `.loadTask`, không phải `.task` (Kiệt "tự làm", 22/12/2026).
 *
 * ── lỗi mà cổng này chặn ──
 *
 * SwiftUI huỷ `.task` ngay khi view rời màn: mở trang con, đổi tab. Lượt đọc đang chạy hỏng theo, sổ hiểu là
 * "không tải được", mà phần lớn trang chỉ đọc khi còn `.loading` hay chỉ đọc một lần. Kết quả thấy trên
 * simulator với mạng chậm 0,9 giây: mở app rồi ghé tab khác một lát là thẻ Koa ở Hôm nay kẹt khung xám, trang
 * Huy chương báo "Không tải được dữ liệu" dù mạng vẫn có. `.loadTask` (ASCND/Design/PageLoading.swift) chạy
 * cùng lúc với `.task` nhưng đọc tới cùng.
 *
 * ── luật ──
 *
 * Trong `apps/ios/ASCND`, một khối `.task { … }` / `.task(id:) { … }` có `await` một hàm đọc (`load…`,
 * `refresh…`) phải là `.loadTask`. Chỗ cố ý muốn dừng theo màn ghi `// load-task: <lý do>` ở dòng ngay trên hay
 * cùng dòng; lý do bắt buộc.
 *
 * Và (23/12): `.task` / `.loadTask` / `.onAppear` không gắn trên một `Group` chỉ có `if` không `else`. Lúc điều kiện
 * còn sai thì nhóm rỗng, SwiftUI không có view nào để chạy việc ấy; nếu chính việc ấy mới làm điều kiện đúng thì
 * khối không bao giờ hiện. Chip đau cơ ở Hôm nay hỏng như vậy từ ngày gộp mà không báo lỗi gì. Thêm nhánh `else`
 * (vd. `Color.clear.frame(height: 0)`), hay ghi `// empty-group: <lý do>` ngay trên `Group`.
 *
 * Bỏ qua `Features/Community` (đóng băng, Kiệt 29/11: chỉ sửa lỗi bảo mật) và `App/UITest` (chỉ bản Debug).
 *
 * ── vùng mù ──
 *
 * Đọc chữ, không đọc kiểu: hàm đọc mang tên khác (`check`, `select`, `open`…) thì không thấy.
 *
 *   node apps/ios/tools/native-load-task.mjs
 *   node apps/ios/tools/native-load-task.mjs --self-test
 */
import { readFileSync, readdirSync, statSync } from 'node:fs';
import { join, relative } from 'node:path';

const ROOT = new URL('../../..', import.meta.url).pathname;
const SCAN = 'apps/ios/ASCND';
const SKIP = [/\/Features\/Community\//, /\/App\/UITest\//];
const START = /^(\s*)\.task(\(.*\))?\s*\{(.*)$/;
const READS = /await\s+(?:self\.)?(?:[\w?!.]+\.)?(?:load|refresh)\w*\(/;
const MARKER = /\/\/\s*load-task:(.*)$/;

export function offences(text) {
  const lines = text.split('\n');
  const out = [];
  for (let i = 0; i < lines.length; i++) {
    const m = START.exec(lines[i]);
    if (!m) continue;
    let block = m[3];
    if (!block.trimEnd().endsWith('}')) {
      const close = `${m[1]}}`;
      let j = i + 1;
      while (j < lines.length && !(lines[j].startsWith(close) && !lines[j].startsWith(`${close}}`))) j++;
      block = lines.slice(i + 1, j).filter((l) => !l.trimStart().startsWith('//')).join('\n');
    }
    if (!READS.test(block)) continue;
    const mark = MARKER.exec(lines[i]) ?? (i > 0 ? MARKER.exec(lines[i - 1]) : null);
    if (mark && mark[1].trim()) continue;
    out.push({ line: i + 1, why: mark ? 'dấu `load-task:` trống, phải ghi lý do' : 'đọc dữ liệu bằng `.task`' });
  }
  return out;
}

const EMPTY = /\/\/\s*empty-group:(.*)$/;

export function emptyGroups(text) {
  const lines = text.split('\n');
  const out = [];
  for (let i = 0; i < lines.length; i++) {
    const m = /^(\s*)Group \{\s*$/.exec(lines[i]);
    if (!m) continue;
    const pad = m[1];
    let j = i + 1;
    while (j < lines.length && !lines[j].startsWith(`${pad}}`)) j++;
    // các dòng ngay dưới Group: chỉ toàn `if … {` và `}` thì nhóm có lúc rỗng
    const top = lines.slice(i + 1, j).filter((l) => /^\s*/.exec(l)[0].length === pad.length + 2 && !l.trimStart().startsWith('//'));
    if (!top.length || !top.every((l) => /^\s*(if .*\{|\})\s*$/.test(l))) continue;
    let k = j + 1, runs = false;
    for (; k < lines.length; k++) {
      const l = lines[k];
      if (l.startsWith(`${pad}.`)) runs ||= /^\s*\.(task|loadTask|onAppear)\b/.test(l);
      else if (!(l.startsWith(`${pad} `) || l.startsWith(`${pad}}`) || l.startsWith(`${pad})`) || l.startsWith(`${pad}//`))) break;
    }
    if (!runs) continue;
    const mark = i > 0 ? EMPTY.exec(lines[i - 1]) : null;
    if (mark && mark[1].trim()) continue;
    out.push({ line: i + 1, why: '`Group` chỉ có `if` mà mang `.task` / `.onAppear`: lúc rỗng việc ấy không chạy' });
  }
  return out;
}

function swiftFiles(dir) {
  const out = [];
  for (const name of readdirSync(dir)) {
    const p = join(dir, name);
    if (statSync(p).isDirectory()) out.push(...swiftFiles(p));
    else if (p.endsWith('.swift')) out.push(p);
  }
  return out;
}

function selfTest() {
  const cases = [
    ['một dòng', '    .task { await book.load() }', 1],
    ['có điều kiện', '    .task { if case .loading = book.phase { await book.load() } }', 1],
    ['nhiều dòng', '    .task {\n      guard book == nil else { return }\n      await b?.loadOnce()\n    }', 1],
    ['theo id', '    .task(id: book.date) { await book.load() }', 1],
    ['hàm của chính view', '    .task { await loadMine() }', 1],
    ['đọc lại', '    .task {\n      await book.refresh()\n    }', 1],
    ['dấu trống', '    // load-task:\n    .task { await book.load() }', 1],
    ['đúng cách', '    .loadTask { await book.load() }', 0],
    ['có lý do', '    // load-task: gốc phiên, dừng khi đăng xuất\n    .task {\n      await f.load()\n    }', 0],
    ['đếm giờ', '    .task {\n      try? await Task.sleep(for: .seconds(1))\n      shown = true\n    }', 0],
    ['chữ trong chú thích', '    .task {\n      // sau đó await book.load() ở chỗ khác\n      shown = true\n    }', 0],
    ['khối sau không tính', '    .task {\n      shown = true\n    }\n    .refreshable { await book.load() }', 0],
  ];
  let bad = 0;
  for (const [name, text, want] of cases) {
    const got = offences(text).length;
    if (got !== want) {
      bad++;
      console.error(`✗ ${name}: thấy ${got}, cần ${want}`);
    }
  }
  const groups = [
    ['nhóm chỉ có if', '    Group {\n      if loaded {\n        card\n      }\n    }\n    .loadTask { x() }', 1],
    ['có else', '    Group {\n      if loaded {\n        card\n      } else {\n        Color.clear\n      }\n    }\n    .loadTask { x() }', 0],
    ['không mang việc', '    Group {\n      if loaded {\n        card\n      }\n    }\n    .padding(4)', 0],
    ['switch', '    Group {\n      switch phase {\n      case .a: x\n      }\n    }\n    .task { x() }', 0],
    ['có lý do', '    // empty-group: ẩn thì không cần đọc\n    Group {\n      if on {\n        card\n      }\n    }\n    .task { x() }', 0],
  ];
  for (const [name, text, want] of groups) {
    const got = emptyGroups(text).length;
    if (got !== want) {
      bad++;
      console.error(`✗ ${name}: thấy ${got}, cần ${want}`);
    }
  }
  if (bad) process.exit(1);
  console.log(`✓ native-load-task: ${cases.length + groups.length} mẫu đúng`);
}

if (process.argv.includes('--self-test')) {
  selfTest();
} else {
  const dir = join(ROOT, SCAN);
  let bad = 0, seen = 0;
  for (const p of swiftFiles(dir)) {
    if (SKIP.some((r) => r.test(p))) continue;
    seen++;
    const text = readFileSync(p, 'utf8');
    for (const o of [...offences(text), ...emptyGroups(text)]) {
      bad++;
      console.error(`✗ ${relative(ROOT, p)}:${o.line} — ${o.why}`);
    }
  }
  if (bad) {
    console.error(`\n${bad} chỗ. Dùng \`.loadTask\` (ASCND/Design/PageLoading.swift), thêm nhánh \`else\` cho nhóm, hay ghi \`// load-task: <lý do>\` / \`// empty-group: <lý do>\` ngay trên.`);
    process.exit(1);
  }
  console.log(`✓ native-load-task: ${seen} tệp, mọi trang đọc dữ liệu bằng \`.loadTask\``);
}
