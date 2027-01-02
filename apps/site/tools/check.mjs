#!/usr/bin/env node
// Kiểm trang web sau khi dựng: node apps/site/build.mjs && node apps/site/tools/check.mjs
// `--build` thì tự dựng trước (cổng native/tools/check.mjs dùng cách này). Bắt những lỗi mắt thường dễ bỏ qua: link chết, ảnh thiếu, script / style viết liền (CSP sẽ chặn), tải từ bên thứ ba,
// ba thứ tiếng lệch khoá, thiếu trang Apple đòi, nhắc tới tính năng đang ẩn.
import { readFileSync, readdirSync, existsSync, statSync } from 'node:fs';
import { execFileSync } from 'node:child_process';
import { dirname, join, relative } from 'node:path';
import { fileURLToPath } from 'node:url';
import { createRequire } from 'node:module';

const site = join(dirname(fileURLToPath(import.meta.url)), '..');
const dist = join(site, 'dist');
if (process.argv.includes('--build')) execFileSync('node', [join(site, 'build.mjs')], { stdio: 'inherit' });
const bad = [];
const walk = (d) => readdirSync(d).flatMap((f) => { const p = join(d, f); return statSync(p).isDirectory() ? walk(p) : [p]; });
const pages = walk(dist).filter((f) => f.endsWith('.html'));
const origin = readFileSync(join(dist, 'robots.txt'), 'utf8').match(/Sitemap: (.*)\/sitemap\.xml/)[1];
const base = new URL(origin).pathname.replace(/\/+$/, '');

for (const file of pages) {
  const name = relative(dist, file);
  const html = readFileSync(file, 'utf8');
  const say = (x) => bad.push(`${name}: ${x}`);
  if (/\sstyle=|<style[\s>]|\son[a-z]+=/i.test(html)) say('có style / sự kiện viết liền');
  for (const [, attrs] of html.matchAll(/<script\b([^>]*)>/g)) if (!/\bsrc=/.test(attrs) && !/type="application\/json"/.test(attrs)) say('có script viết liền');
  if (!html.includes('http-equiv="Content-Security-Policy"')) say('thiếu CSP');
  const connect = html.match(/connect-src ([^;]+)/)?.[1];
  if (!name.includes('reset-password') && connect !== "'none'") say(`connect-src phải là 'none', đang là ${connect}`);
  const licences = name.includes('licenses');
  for (const [, attr, url] of html.matchAll(/\s(src|href)="([^"]+)"/g)) {
    if (/^(mailto:|ascnd:|#)/.test(url)) {
      if (url[0] === '#' && url.length > 1 && !html.includes(`id="${url.slice(1)}"`)) say(`neo chết ${url}`);
      continue;
    }
    if (/^(https?:)?\/\//.test(url)) { if (!url.startsWith(origin) && !(licences && attr === 'href')) say(`gọi ra ngoài ${url}`); continue; }
    const [path, hash] = url.slice(base.length).split('#');
    const target = join(dist, path.endsWith('/') ? `${path}index.html` : path);
    if (!existsSync(target)) say(`link chết ${url}`);
    else if (hash && !readFileSync(target, 'utf8').includes(`id="${hash}"`)) say(`neo chết ${url}`);
  }
  for (const [img] of html.matchAll(/<img\b[^>]*>/g)) if (!/\salt="/.test(img)) say(`ảnh thiếu alt ${img}`);
  if ((html.match(/<h1[\s>]/g) || []).length < 1) say('thiếu h1');
}
for (const f of walk(join(dist, 'assets')).filter((x) => /\.(css|js)$/.test(x))) {
  for (const [u] of readFileSync(f, 'utf8').matchAll(/url\(["']?https?:[^)]+|@import[^;]+/g)) bad.push(`${relative(dist, f)}: tải từ ngoài ${u}`);
}

// Ba thứ tiếng: cùng khoá, cùng số mục.
const shape = (v) => (Array.isArray(v) ? v.map(shape) : v && typeof v === 'object' ? Object.fromEntries(Object.keys(v).sort().map((k) => [k, shape(v[k])])) : typeof v);
const text = Object.fromEntries(['en', 'vi', 'es'].map((l) => [l, readFileSync(join(site, 'content', `${l}.json`), 'utf8')]));
for (const l of ['vi', 'es']) if (JSON.stringify(shape(JSON.parse(text[l]))) !== JSON.stringify(shape(JSON.parse(text.en)))) bad.push(`content/${l}.json lệch khoá với en.json`);

// Apple 2.3: trang chủ và trợ giúp không quảng cáo thứ người dùng chưa có (Koa Coach ẩn: D6, kể bằng lời: D7, Cộng đồng khoá).
for (const l of ['en', 'vi', 'es']) {
  const { home, help } = JSON.parse(text[l]);
  const hit = JSON.stringify({ home, help }).match(/Koa Coach|Hỏi Koa|Ask Koa|Pregunta a Koa|Cộng đồng|Community|Comunidad|Ghi hôm nay|Log today/i);
  if (hit) bad.push(`content/${l}.json nhắc tính năng đang ẩn: ${hit[0]}`);
  for (const p of ['', 'help/', 'privacy/', 'terms/', 'ai-data/', 'licenses/', 'delete-account/', 'reset-password/']) {
    if (!existsSync(join(dist, l === 'en' ? '' : l, p, 'index.html'))) bad.push(`thiếu trang ${l}/${p}`);
  }
}
const headers = readFileSync(join(dist, '_headers'), 'utf8');
for (const h of ['Strict-Transport-Security', 'nosniff', "frame-ancestors 'none'", 'Permissions-Policy', 'no-store']) if (!headers.includes(h)) bad.push(`_headers thiếu ${h}`);

// Bản dùng thử: bấm ngẫu nhiên vào đúng những nút đang hiện, ba thứ tiếng. Không được vỡ, không được hiện chữ hỏng.
const demo = createRequire(import.meta.url)('../src/demo.js');
for (const l of ['en', 'vi', 'es']) {
  const env = JSON.parse(readFileSync(join(dist, l === 'en' ? '' : l, 'index.html'), 'utf8').match(/id="demo-env">([^]*?)<\/script>/)[1]);
  const V = demo.kit(env);
  let seed = 7, seen = new Set();
  const dice = (n) => (seed = (seed * 48271) % 2147483647) % n;
  for (let run = 0; run < 60; run++) {
    const s = demo.fresh();
    for (let k = 0; k < 120; k++) {
      const html = V.screen(s);
      seen.add(s.screen);
      if (/undefined|NaN|null|%@|lld/.test(html)) { bad.push(`demo ${l}: chữ hỏng ở màn ${s.screen}`); run = 60; break; }
      const acts = [...html.matchAll(/data-act="(\w+)"(?: data-arg="([^"]+)")?/g)];
      const [, act, arg] = acts[dice(acts.length)];
      demo.press(s, act, arg);
    }
  }
  if (seen.size !== 8) bad.push(`demo ${l}: chỉ tới được ${[...seen]}`);
}

if (bad.length) { console.error(`✘ ${bad.length} lỗi:\n${bad.map((x) => `  ${x}`).join('\n')}`); process.exit(1); }
console.log(`✔ ${pages.length} trang: link, ảnh, CSP, ba thứ tiếng, header đều ổn`);
