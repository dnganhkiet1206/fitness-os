#!/usr/bin/env node
// Trang hỗ trợ tĩnh của ASCND (#527, 23/10) — không phụ thuộc gói nào: `node apps/site/build.mjs`.
//
// Nguồn:
// - văn bản pháp lý: apps/ios/ASCND/Resources/legal-content.json (app chỉ dẫn sang đây, trước hiện trong
//   Cài đặt → Chính sách & Pháp lý), để web và app không bao giờ lệch nhau;
// - Supabase (host + key publishable): apps/ios/Config/Backend.xcconfig;
// - chữ riêng của site: content/{en,vi,es}.json; tên miền, email: site.config.json.
//
// Ra: dist/ — tiếng Anh ở gốc, tiếng Việt ở /vi/, tiếng Tây Ban Nha ở /es/.
// SITE_URL=… đè siteUrl (vd. bản xem thử trên máy: SITE_URL=http://localhost:4321).
import { readFileSync, writeFileSync, mkdirSync, rmSync, cpSync, readdirSync } from 'node:fs';
import { dirname, join } from 'node:path';
import { fileURLToPath } from 'node:url';
import { createRequire } from 'node:module';

const here = dirname(fileURLToPath(import.meta.url));
const repo = join(here, '..', '..');
const out = join(here, 'dist');

const config = JSON.parse(readFileSync(join(here, 'site.config.json'), 'utf8'));
const siteUrl = (process.env.SITE_URL || config.siteUrl).replace(/\/+$/, '');
const base = new URL(siteUrl).pathname.replace(/\/+$/, ''); // '' hoặc '/fitness-os' (GitHub Pages)
const legal = JSON.parse(readFileSync(join(repo, 'apps/ios/ASCND/Resources/legal-content.json'), 'utf8'));
const xcconfig = readFileSync(join(repo, 'apps/ios/Config/Backend.xcconfig'), 'utf8');
const xc = (key) => xcconfig.match(new RegExp(`^${key}\\s*=\\s*(\\S+)`, 'm'))?.[1] ?? '';
// Logo đọc thẳng từ mã nguồn app.
const core = (p) => readFileSync(join(repo, 'apps/ios/Packages/ASCNDKit/Sources/ASCNDCore', p), 'utf8');
const need = (m, what) => { if (!m) throw new Error(`Không đọc được ${what} từ mã nguồn app`); return m; };
const logoPath = need(core('Koa/RoomLook.swift').match(/static let logo = "([^"]+)"/), 'logo')[1];
const logo = `<svg class="logo" viewBox="-46 -40 92 80" aria-hidden="true"><path d="${logoPath}" /></svg>`;
const supabase = { url: `https://${xc('ASCND_SUPABASE_HOST')}`, key: xc('ASCND_SUPABASE_KEY') };

const resource = (f) => JSON.parse(readFileSync(join(repo, 'apps/ios/ASCND/Resources', f), 'utf8'));
const notices = resource('third-party-notices.json');
const strings = resource('Localizable.xcstrings').strings;

const langs = ['en', 'vi', 'es'];
// Bản dùng thử (src/demo.js): gom mọi khoá chữ nó gọi rồi lấy đúng câu của app.
const demo = createRequire(import.meta.url)('./src/demo.js');
const demoKeys = [...new Set([...readFileSync(join(here, 'src/demo.js'), 'utf8').matchAll(/\bt\('([^']+)'/g)].map((m) => m[1]))];
const demoText = (l) => Object.fromEntries(demoKeys.map((k) => [k, need(strings[k]?.localizations?.[l]?.stringUnit?.value, `chữ ${k} (${l})`)]));
const content = Object.fromEntries(langs.map((l) => [l, JSON.parse(readFileSync(join(here, 'content', `${l}.json`), 'utf8'))]));
const prefix = (l) => (l === 'en' ? '' : `/${l}`);

// Trang chủ là landing (Kiệt yêu cầu 23/10); các trang còn lại như mock bản 1.
const pages = [
  { id: 'home', path: '/', nav: false },
  { id: 'help', path: '/help/', nav: true },
  { id: 'privacy', path: '/privacy/', nav: true },
  { id: 'terms', path: '/terms/', nav: true },
  { id: 'ai', path: '/ai-data/', nav: true },
  { id: 'licenses', path: '/licenses/', nav: true },
  { id: 'account', path: '/delete-account/', nav: true },
  { id: 'about', path: '/about/', nav: true },
  { id: 'reset', path: '/reset-password/', nav: false },
];
const href = (l, id) => `${base}${prefix(l)}${pages.find((p) => p.id === id).path}`;
const asset = (p) => `${base}/assets/${p}`;

const esc = (s) => String(s).replace(/[&<>"']/g, (c) => ({ '&': '&amp;', '<': '&lt;', '>': '&gt;', '"': '&quot;', "'": '&#39;' })[c]);
const slug = (s) => s.toLowerCase().normalize('NFD').replace(/[\u0300-\u036f]/g, '').replace(/đ/g, 'd').replace(/[^a-z0-9]+/g, '-').replace(/^-|-$/g, '');

function emailHTML(t, subject) {
  if (!config.supportEmail) return `<span class="todo">${esc(t.common.emailMissing)}</span>`;
  const q = subject ? `?subject=${encodeURIComponent(subject)}` : '';
  return `<a href="mailto:${esc(config.supportEmail)}${q}">${esc(config.supportEmail)}</a>`;
}
const operatorHTML = (t) => (config.operatorName ? esc(config.operatorName) : `<span class="todo">${esc(t.common.operatorMissing)}</span>`);

// legal-content.json để chỗ trống "[email hỗ trợ]" (giống app) — web thay bằng email thật.
const fillLegal = (s, t) => esc(s).replace(/\[email hỗ trợ\]/g, emailHTML(t));

function legalBlocks(blocks, t, idPrefix) {
  return blocks
    .map((b) => {
      const id = `${idPrefix}-${slug(b.title)}`;
      const lead = b.intro ? `<p>${fillLegal(b.intro, t)}</p>` : '';
      const body = b.body ? `<p>${fillLegal(b.body, t)}</p>` : '';
      const list = b.bullets ? `<ul>${b.bullets.map((x) => `<li>${fillLegal(x, t)}</li>`).join('')}</ul>` : '';
      return `<section class="block" id="${id}"><h3>${esc(b.title)}</h3>${lead}${body}${list}</section>`;
    })
    .join('');
}

function toc(parts, t) {
  const items = parts
    .map((p) => `<li><a href="#${p.id}">${esc(p.title)}</a><ol>${p.blocks.map((b) => `<li><a href="#${p.idPrefix}-${slug(b.title)}">${esc(b.title)}</a></li>`).join('')}</ol></li>`)
    .join('');
  return `<details class="toc"><summary>${esc(t.common.contents)}</summary><ol>${items}</ol></details>`;
}

// Mục lục cạnh bên (máy tính): ghim khi cuộn, sáng mục đang đọc.
function tocSide(parts, t) {
  return `<aside class="toc-side" aria-label="${esc(t.common.contents)}"><p>${esc(t.common.contents)}</p><ol>${parts
    .map((p) => `<li><a href="#${p.id}">${esc(p.title)}</a><ol>${p.blocks.map((b) => `<li><a href="#${p.idPrefix}-${slug(b.title)}">${esc(b.title)}</a></li>`).join('')}</ol></li>`)
    .join('')}</ol></aside>`;
}
const legalBody = (parts, t) =>
  `<div class="legal-layout">${tocSide(parts, t)}<div class="legal-flow">${toc(parts, t)}${parts
    .map((x) => `<section class="legal" id="${x.id}"><h2>${esc(x.title)}</h2>${legalBlocks(x.blocks, t, x.idPrefix)}</section>`)
    .join('')}</div></div>`;

const icons = {
  plus: '<svg viewBox="0 0 24 24" aria-hidden="true"><path d="M12 5v14M5 12h14" /></svg>',
  chart: '<svg viewBox="0 0 24 24" aria-hidden="true"><path d="M5 19 12 5l7 14M8.5 12h7" /></svg>',
  check: '<svg viewBox="0 0 24 24" aria-hidden="true"><path d="m5 12.5 4.5 4.5L19 7.5" /></svg>',
  minus: '<svg viewBox="0 0 24 24" aria-hidden="true"><path d="M6 12h12" /></svg>',
  phone: '<svg viewBox="0 0 24 24" aria-hidden="true"><rect x="7" y="2.5" width="10" height="19" rx="2.5" /><path d="M10.5 18.5h3" /></svg>',
  next: '<svg viewBox="0 0 24 24" aria-hidden="true"><path d="m9 5 7 7-7 7" /></svg>',
  mail: '<svg viewBox="0 0 24 24" aria-hidden="true"><rect x="3.5" y="5.5" width="17" height="13" rx="3" /><path d="m4.5 7 7.5 6 7.5-6" /></svg>',
};
const icon = (k) => (typeof icons[k] === 'function' ? icons[k]() : icons[k]);

function mailButton(t, subject, label) {
  if (!config.supportEmail) return `<span class="button button--ghost is-disabled">${icon('mail')}${esc(label)} <span class="todo">${esc(t.common.emailMissing)}</span></span>`;
  return `<a class="button" href="mailto:${esc(config.supportEmail)}?subject=${encodeURIComponent(subject)}">${icon('mail')}${esc(label)}</a>`;
}

// ---- Tranh ----
// Koa xuất từ chính app bằng tools/export-koa.sh; cảnh tập quay từ Motion Kit bằng tools/render-film.sh; giao diện app trên trang chủ vẽ bằng src/demo.js, tấm xin phép AI chụp bằng tools/capture-app-screens.sh.
const art = (n, cls = '', attrs = 'alt=""') => `<img class="${cls}" src="${asset(`img/scene/${n}.webp`)}" ${attrs} decoding="async">`;
const lazy = 'alt="" loading="lazy"';
// Kích thước đọc từ chính tệp (WebP VP8), để chụp lại màn hình không phải sửa số ở đây.
const size = (p) => { const b = readFileSync(join(here, 'src', p)); return [b.readUInt16LE(26) & 0x3fff, b.readUInt16LE(28) & 0x3fff]; };
const screen = (l, n, alt, [w, h] = size(`img/app/${l}-${n}.webp`)) => `<img src="${asset(`img/app/${l}-${n}.webp`)}" width="${w}" height="${h}" alt="${esc(alt)}" loading="lazy" decoding="async">`;
const count = (n) => readdirSync(join(here, 'src/img/film', n)).filter((f) => /^\d+\.webp$/.test(f)).length;

// ---- Nội dung từng trang ----

const render = {
  // Trang chủ là một buổi tập: đèn studio bật lên, cuộn là làm trọn một rep squat, rồi mới tới app.
  // Cảnh tập quay từ Motion Kit của ASCND (tools/render-film.sh). App chưa phát hành: không nút tải, không thu email, không đo lường.
  home(t, l) {
    const h = t.home;
    const halves = ([a, b]) => `<span class="half"><span>${esc(a)}</span></span> <span class="half half--end"><span>${esc(b)}</span></span>`;
    const lines = (x) => x.split(/(?<=\.) /).map((y) => `<span>${esc(y)}</span>`).join(' ');
    const env = { lang: l, text: demoText(l), barbell: h.demo.barbell, art: asset('img/demo/'), logo: logoPath };
    const V = demo.kit(env), s = demo.fresh();
    const cards = ['plan', 'set', 'rest', 'gains'];
    const tryIt = (cls = '') => `<button type="button" class="button try${cls}" data-try>${esc(h.demo.open)}</button>`;
    const still = (attrs) => `<picture class="still"><source media="(max-aspect-ratio: 9/10)" srcset="${asset('img/film/tall/000.webp')}"><img src="${asset('img/film/wide/000.webp')}" width="1920" height="1080" alt="" ${attrs}></picture>`;
    return `
      <section class="film" data-film data-frames="${asset('img/film/')}" data-wide="${count('wide')}" data-tall="${count('tall')}">
        <div class="film__stage">
          ${still('fetchpriority="high"')}
          <canvas class="film__canvas" aria-hidden="true"></canvas>
          <div class="hero">
            <h1 class="split">${halves(h.title)}</h1>
            <p class="hero__lead">${esc(h.lead)}</p>
            <p class="hero__soon soon">${esc(h.soon)}</p>
            <p class="hero__try">${tryIt()}</p>
          </div>
          ${h.beats.map((b, k) => `<p class="beat beat--${k + 1}" data-beat><span>${esc(b)}</span></p>`).join('')}
        </div>
      </section>

      <section class="tour" aria-label="${esc(h.today.label)}">
        ${h.today.steps.map(([, x, y], k) => `<div class="tour__row tour__row--${cards[k]}"><div class="tour__text"><h2>${lines(x)}</h2><p class="lead">${esc(y)}</p></div><div class="ui" data-card="${cards[k]}">${V[cards[k]](s, true)}</div></div>`).join('')}
        <div class="tour__try"><h2>${esc(h.demo.title)}</h2><p class="lead">${esc(h.demo.body)}</p>${tryIt()}</div>
      </section>

      <dl class="facts">${h.facts.map(([x, y]) => `<div><dt>${esc(x)}</dt><dd>${esc(y)}</dd></div>`).join('')}</dl>

      <section class="move" aria-labelledby="move">
        <div class="move__text"><h2 id="move">${esc(h.move.title)}</h2><p class="lead">${esc(h.move.body)}</p></div>
        <div class="turn" data-turn data-frames="${asset('img/film/turn/')}" data-count="${count('turn') - 1}" data-label="${esc(h.move.hint)}">
          <img src="${asset('img/film/turn/006.webp')}" width="1200" height="1200" alt="${esc(h.move.alt)}" loading="lazy" decoding="async">
          <canvas width="1200" height="1200" aria-hidden="true"></canvas>
          <p class="turn__hint" aria-hidden="true"><svg viewBox="0 0 48 16"><path d="M8 3 3 8l5 5M40 3l5 5-5 5M3 8h42" /></svg>${esc(h.move.hint)}</p>
        </div>
      </section>

      <section class="mate" aria-labelledby="mate" data-koa data-frames="${asset('img/film/koa/')}" data-count="${count('koa')}">
        <h2 id="mate">${esc(h.koa.title)}</h2>
        <div class="mate__koa"><img src="${asset('img/film/koa/000.webp')}" width="1200" height="960" alt="${esc(h.koa.alt)}" ${lazy}><canvas width="1200" height="960" aria-hidden="true"></canvas></div>
        <p class="lead">${esc(h.koa.body)}</p>
      </section>

      <section class="speak" aria-labelledby="speak">
        <h2 id="speak">${esc(h.speak.title)}</h2>
        <p class="lead">${esc(h.speak.body)}</p>
        <div class="speak__row">${langs.map((x) => `<a class="say" href="${href(x, 'home')}" hreflang="${x}" lang="${x}" data-lang="${x}"${x === l ? ' aria-current="true"' : ''}><b>${esc(strings['today.start'].localizations[x].stringUnit.value)}</b><span>${esc(content[x].name)}</span></a>`).join('')}</div>
      </section>

      <section class="trust" aria-labelledby="trust">
        <h2 id="trust">${esc(h.trust.title)}</h2>
        <div class="trust__body">
          <dl class="lines">${h.trust.items.map(([a, b]) => `<div><dt>${esc(a)}</dt><dd>${esc(b)}</dd></div>`).join('')}</dl>
          <div class="sheet">${screen(l, 'consent', h.trust.alt)}</div>
        </div>
        <p><a class="more" href="${href(l, 'privacy')}">${esc(h.trust.link)}</a></p>
      </section>

      <section class="end" aria-labelledby="end" data-end>
        ${still('loading="lazy"')}
        <canvas class="film__canvas" aria-hidden="true"></canvas>
        <div class="hero">
          <h2 id="end" class="split">${halves(h.end.title)}</h2>
          <p class="hero__lead">${esc(h.end.body)}</p>
          <p class="hero__soon soon">${esc(h.soon)}</p>
        </div>
      </section>

      <dialog class="demo" data-demo aria-label="${esc(h.demo.badge)}">
        <div class="demo__bar"><span>${esc(h.demo.badge)}</span><button type="button" data-again>${esc(h.demo.again)}</button><button type="button" data-leave>${esc(h.demo.close)}</button></div>
        <div class="demo__side">
          ${h.today.steps.map(([, x, y], k) => `<div data-step${k ? ' hidden' : ''}><h2>${lines(x)}</h2><p class="lead">${esc(y)}</p></div>`).join('')}
          <nav class="rail">${h.today.steps.map(([x], k) => `<button type="button" data-go="${['today', 'workout', 'rest', 'progress'][k]}">${esc(x)}</button>`).join('')}</nav>
          <p class="note">${esc(h.demo.body)}</p>
        </div>
        <div class="ui app" data-app></div>
      </dialog>
      <script type="application/json" id="demo-env">${JSON.stringify(env).replace(/</g, '\\u003c')}</script>`;
  },

  help(t, l) {
    const h = t.help;
    return `
      <header class="page-head"><h1>${esc(h.title)}</h1><p class="lead">${esc(h.lead)}</p></header>
      <section class="quick" aria-labelledby="quick"><h2 id="quick">${esc(h.quickTitle)}</h2>
        <ul>${h.quick.map(([id, x]) => `<li><a href="${href(l, id)}"><span>${esc(x)}</span>${icon('next')}</a></li>`).join('')}</ul></section>
      <section aria-labelledby="faq"><h2 id="faq">${esc(h.faqTitle)}</h2>
        <div class="faq">${h.faq.map((f) => `<details><summary>${esc(f.q)}</summary><p>${esc(f.a)}</p></details>`).join('')}</div>
      </section>
      <section aria-labelledby="guides"><h2 id="guides">${esc(h.guidesTitle)}</h2>
        <div class="guides">${h.guides.map((g) => `<div><h3>${esc(g.title)}</h3>${g.steps.map((s) => `<p>${esc(s)}</p>`).join('')}</div>`).join('')}</div>
      </section>
      <section class="panel" id="report" aria-labelledby="report-title"><h2 id="report-title">${esc(h.reportTitle)}</h2>
        <p>${esc(h.reportBody)}</p>
        <ol class="steps">${h.reportSteps.map((x) => `<li>${esc(x)}</li>`).join('')}</ol></section>
      <section class="contact" id="contact" aria-labelledby="contact-title"><h2 id="contact-title">${esc(h.contactTitle)}</h2><p>${esc(h.contactBody)}</p>${mailButton(t, 'ASCND', h.contactButton)}</section>`;
  },

  privacy(t, l) {
    const p = t.privacy;
    const L = legal[l];
    const parts = [
      { id: 'policy', idPrefix: 'p', title: L.privacy.title, blocks: L.privacy.blocks },
      { id: 'data-ai', idPrefix: 'ai', title: p.dataPart, blocks: L.data.blocks },
    ];
    const operator = esc(p.operator).replace('{operator}', operatorHTML(t)).replace('{email}', emailHTML(t));
    return `
      <header class="page-head"><h1>${esc(p.title)}</h1><p class="lead">${esc(p.lead)}</p><p class="meta">${operator}</p></header>
      <section class="glance" aria-labelledby="glance"><h2 id="glance">${esc(p.glanceTitle)}</h2>
        <div class="table-wrap"><table><thead><tr>${p.glanceHead.map((x) => `<th scope="col">${esc(x)}</th>`).join('')}</tr></thead>
        <tbody>${p.glance.map((r) => `<tr><th scope="row">${esc(r[0])}</th><td>${esc(r[1])}</td><td>${esc(r[2])}</td></tr>`).join('')}</tbody></table></div>
        <p class="note">${esc(p.glanceNote)}</p>
      </section>
      ${legalBody(parts, t)}
      <p class="note"><a href="${href(l, 'terms')}#health">${esc(p.healthLink)}</a></p>`;
  },

  terms(t, l) {
    const p = t.terms;
    const L = legal[l];
    const parts = [
      { id: 'terms', idPrefix: 't', title: L.terms.title, blocks: L.terms.blocks },
      { id: 'health', idPrefix: 'h', title: p.healthPart, blocks: L.health.blocks },
    ];
    return `
      <header class="page-head"><h1>${esc(p.title)}</h1><p class="lead">${esc(p.lead)}</p></header>
      ${legalBody(parts, t)}`;
  },

  // Dữ liệu AI: danh sách "mỗi tính năng gửi gì" đọc từ chính chữ của màn xin phép trong app, nên web không kể khác app.
  ai(t, l) {
    const a = t.ai;
    const s = (k) => esc(strings[`aiconsent.${k}`].localizations[l].stringUnit.value);
    return `
      <header class="page-head"><h1>${esc(a.title)}</h1><p class="lead">${esc(a.lead)}</p></header>
      <section aria-labelledby="sent"><h2 id="sent">${esc(a.sentTitle)}</h2><p class="prose">${esc(a.sentBody)}</p>
        <dl class="lines lines--after">${['food', 'suggest', 'review', 'photo'].map((k) => `<div><dt>${s(k)}</dt><dd>${s(`${k}.data`)}</dd></div>`).join('')}</dl></section>
      <section aria-labelledby="never"><h2 id="never">${esc(a.neverTitle)}</h2>
        <ul class="ticks ticks--muted">${a.never.map((x) => `<li>${icon('minus')}<span>${esc(x)}</span></li>`).join('')}</ul></section>
      <section class="panel" aria-labelledby="off"><h2 id="off">${esc(a.offTitle)}</h2>
        <ol class="steps">${a.off.map((x) => `<li>${esc(x)}</li>`).join('')}</ol><p class="note">${esc(a.offNote)}</p></section>
      <section aria-labelledby="yours"><h2 id="yours">${esc(a.yoursTitle)}</h2><p class="prose">${esc(a.yours)}</p>
        <a class="more" href="${href(l, 'privacy')}#data-ai">${esc(a.link)}</a></section>`;
  },

  // Giấy phép: cùng tệp app đóng gói (third-party-notices.json) và cùng chữ với màn cũ trong app (Localizable.xcstrings),
  // nên thêm một thư viện là web tự có. Văn bản giấy phép giữ tiếng Anh: bản gốc mới có giá trị pháp lý.
  licenses(t, l) {
    const s = (k) => esc(strings[k].localizations[l].stringUnit.value);
    const site = (x) => `<a href="${esc(x.url)}" rel="noreferrer">${esc(x.url.replace(/^https?:\/\/|\/$/g, ''))}</a>`;
    const full = (x) => `<details><summary><span>${esc(x.name)} <small>${esc(x.license)}</small></span></summary><p class="note">${site(x)}</p><pre lang="en" tabindex="0">${esc(x.text)}</pre></details>`;
    const part = (id, body) => `<section class="licences" aria-labelledby="${id}"><h2 id="${id}">${s(`licenses.section.${id}`)}</h2>${body}</section>`;
    return `
      <header class="page-head"><h1>${esc(t.licenses.title)}</h1><p class="lead">${esc(t.licenses.lead)}</p></header>
      ${part('libraries', `<div class="faq">${notices.libraries.map(full).join('')}</div>`)}
      ${part('copied', `<div class="faq">${notices.copied.map(full).join('')}</div>`)}
      ${part('credits', `<dl class="lines">${notices.credits.map((x) => `<div><dt>${esc(x.name)}</dt><dd>${s(x.usage)}<br>${esc(x.license)} · ${site(x)}</dd></div>`).join('')}</dl>`)}`;
  },

  account(t) {
    const a = t.account;
    return `
      <header class="page-head"><h1>${esc(a.title)}</h1><p class="lead">${esc(a.lead)}</p></header>
      <section class="panel" aria-labelledby="in-app"><h2 id="in-app">${esc(a.inAppTitle)}</h2>
        <ol class="steps">${a.inAppSteps.map((s) => `<li>${esc(s)}</li>`).join('')}</ol>
        <p class="note">${esc(a.inAppNote)}</p>
      </section>
      <div class="pair">
        <section aria-labelledby="removed"><h2 id="removed">${esc(a.removedTitle)}</h2>
          <ul class="ticks">${a.removed.map((s) => `<li>${icon('check')}<span>${esc(s)}</span></li>`).join('')}</ul></section>
        <section aria-labelledby="kept"><h2 id="kept">${esc(a.keptTitle)}</h2>
          <ul class="ticks ticks--muted">${a.kept.map((s) => `<li>${icon('minus')}<span>${esc(s)}</span></li>`).join('')}</ul></section>
      </div>
      <section class="contact" aria-labelledby="by-email">
        <div><h2 id="by-email">${esc(a.emailTitle)}</h2><p>${esc(a.emailBody)}</p></div>
        ${mailButton(t, a.emailSubject, a.emailButton)}
      </section>`;
  },

  about(t) {
    const a = t.about;
    return `
      <header class="page-head"><h1>${esc(a.title)}</h1><p class="lead">${esc(a.lead)}</p></header>
      <div class="prose">${a.body.map((x) => `<p>${esc(x)}</p>`).join('')}</div>
      <section aria-labelledby="principles"><h2 id="principles">${esc(a.principlesTitle)}</h2>
        <dl class="lines">${a.principles.map(([h, b]) => `<div><dt>${esc(h)}</dt><dd>${esc(b)}</dd></div>`).join('')}</dl></section>
      <section aria-labelledby="status"><h2 id="status">${esc(a.statusTitle)}</h2><p class="prose">${esc(a.status)}</p></section>`;
  },

  notFound(t, l) {
    const n = t.notFound;
    return `
      <div class="lost"><div class="koa lost__koa">${art('koa-bedtime', 'koa__open')}</div>
        <h1>${esc(n.title)}</h1><p class="lead">${esc(n.lead)}</p><a class="button" href="${href(l, 'home')}">${esc(n.button)}</a></div>`;
  },

  // Đặt lại mật khẩu: HTML có đủ mọi trạng thái, `reset.js` chỉ bật một. Không JS thì hiện
  // lời hướng dẫn "Quên mật khẩu?" (trạng thái nolink) — không bao giờ là trang trống.
  reset(t) {
    const r = t.reset;
    const openApp = (state) => `<a class="button" data-open-app="${state}" href="${config.appScheme}:///">${esc(t.common.openApp)}</a>`;
    return `
      <div class="reset panel" data-reset data-supabase-url="${esc(supabase.url)}" data-supabase-key="${esc(supabase.key)}" data-scheme="${esc(config.appScheme)}">
        <section data-state="checking" hidden><h1>${esc(r.title)}</h1><p class="lead" role="status">${esc(r.checking)}</p></section>
        <section data-state="form" hidden>
          <h1>${esc(r.title)}</h1><p class="lead">${esc(r.lead)}</p>
          <form class="form" data-password-form novalidate>
            <label class="field"><span>${esc(r.newLabel)}</span>
              <span class="field__row"><input name="password" type="password" autocomplete="new-password" minlength="6" required aria-describedby="rule">
              <button type="button" class="field__toggle" data-toggle data-show="${esc(r.show)}" data-hide="${esc(r.hide)}">${esc(r.show)}</button></span></label>
            <label class="field"><span>${esc(r.confirmLabel)}</span>
              <span class="field__row"><input name="confirm" type="password" autocomplete="new-password" minlength="6" required></span></label>
            <p class="hint" id="rule">${esc(r.rule)}</p>
            <p class="error" data-error role="alert" hidden></p>
            <button class="button button--block" type="submit" data-submit data-saving="${esc(r.saving)}">${esc(r.submit)}</button>
          </form>
          <a class="button button--ghost button--block" data-open-app="form" href="${config.appScheme}:///">${esc(t.common.openApp)}</a>
        </section>
        <section data-state="done" hidden><div class="badge badge--ok">${icon('check')}</div><h1>${esc(r.doneTitle)}</h1><p class="lead">${esc(r.doneBody)}</p>${openApp('done')}</section>
        <section data-state="expired" hidden><h1>${esc(r.expiredTitle)}</h1><p class="lead">${esc(r.expiredBody)}</p><button class="button" type="button" data-ask>${esc(r.askSubmit)}</button></section>
        <section data-state="device" hidden><h1>${esc(r.deviceTitle)}</h1><p class="lead">${esc(r.deviceBody)}</p>${openApp('device')}</section>
        <section data-state="ask" hidden>
          <h1>${esc(r.askTitle)}</h1><p class="lead">${esc(r.askBody)}</p>
          <form class="form" data-ask-form novalidate>
            <label class="field"><span>${esc(r.emailLabel)}</span>
              <span class="field__row"><input name="email" type="email" autocomplete="email" autocapitalize="off" spellcheck="false" required></span></label>
            <p class="error" data-error role="alert" hidden></p>
            <button class="button button--block" type="submit" data-submit data-saving="${esc(r.sending)}">${esc(r.askSubmit)}</button>
          </form>
        </section>
        <section data-state="sent" hidden><div class="badge badge--ok">${icon('mail')}</div><h1>${esc(r.sentTitle)}</h1><p class="lead">${esc(r.sentBody)}</p><p class="note">${esc(r.sentNote)}</p><button class="button button--ghost" type="button" data-ask>${esc(r.again)}</button></section>
        <section data-state="nolink"><h1>${esc(r.noLinkTitle)}</h1><p class="lead">${esc(r.noLinkBody)}</p>${openApp('nolink')}</section>
        <script type="application/json" data-strings>${JSON.stringify({
          tooShort: r.tooShort, mismatch: r.mismatch, weak: r.errWeak, same: r.errSame, rate: r.errRate, offline: r.errOffline, generic: r.errGeneric,
          email: r.emailInvalid, send: r.errSend,
        }).replace(/</g, '\\u003c')}</script>
      </div>`;
  },
};

// ---- Khung trang ----

// Một chính sách cho mọi trang: không script / style viết liền, không tải gì từ bên thứ ba. Chỉ trang đặt lại mật khẩu
// được gọi mạng, và chỉ tới Supabase. `frame-ancestors` chỉ có hiệu lực ở header nên nằm riêng trong _headers.
const csp = (id) =>
  [`default-src 'none'`, `script-src 'self'`, `style-src 'self'`, `img-src 'self'`, `font-src 'self'`,
    `connect-src ${id === 'reset' ? supabase.url : `'none'`}`, `form-action 'none'`, `base-uri 'none'`].join('; ');

function layout(l, page, body) {
  const t = content[l];
  const lost = page.id === 'notFound';
  const isReset = page.id === 'reset';
  const at = lost ? 'home' : page.id;
  const heading = lost ? t.notFound.title : page.id === 'help' ? t.common.home : [t[page.id].title].flat().join(' ');
  const title = page.id === 'home' ? `ASCND · ${heading}` : page.id === 'help' ? heading : `${heading} · ASCND`;
  const desc = t[page.id].lead;
  const link = (id) => `<a href="${href(l, id)}"${id === page.id ? ' aria-current="page"' : ''}>${esc(t.nav[id])}</a>`;
  const langLinks = langs
    .map((x) => `<a href="${href(x, at)}" hreflang="${x}" lang="${x}" data-lang="${x}"${x === l ? ' aria-current="true"' : ''}>${esc(content[x].name)}</a>`)
    .join('');
  const url = `${siteUrl}${prefix(l)}${page.path}`;
  const index = !isReset && !lost && !config.draft;
  return `<!doctype html>
<html lang="${l}">
<head>
<meta charset="utf-8">
<meta http-equiv="Content-Security-Policy" content="${csp(page.id)}">
<meta name="viewport" content="width=device-width, initial-scale=1, viewport-fit=cover">
<title>${esc(title)}</title>
<meta name="description" content="${esc(desc)}">
${page.id === 'home' ? '<meta name="color-scheme" content="dark">\n<meta name="theme-color" content="#000000">' : '<meta name="color-scheme" content="dark light">\n<meta name="theme-color" content="#000000" media="(prefers-color-scheme: dark)">\n<meta name="theme-color" content="#f7f4ee" media="(prefers-color-scheme: light)">'}
<meta name="referrer" content="${isReset ? 'no-referrer' : 'strict-origin-when-cross-origin'}">
${index ? '' : '<meta name="robots" content="noindex">'}
${lost ? '' : `<link rel="canonical" href="${url}">${langs.map((x) => `<link rel="alternate" hreflang="${x}" href="${siteUrl}${prefix(x)}${page.path}">`).join('')}<link rel="alternate" hreflang="x-default" href="${siteUrl}${page.path}">`}
${isReset || lost ? '' : `<meta property="og:type" content="website"><meta property="og:title" content="${esc(title)}"><meta property="og:description" content="${esc(desc)}"><meta property="og:url" content="${url}"><meta property="og:image" content="${siteUrl}/assets/img/og.jpg"><meta property="og:image:width" content="1200"><meta property="og:image:height" content="630"><meta name="twitter:card" content="summary_large_image">`}
<link rel="icon" href="${asset('img/favicon.png')}">
<link rel="apple-touch-icon" href="${asset('img/icon.png')}">
<link rel="preload" href="${asset('font/mona-sans.woff2')}" as="font" type="font/woff2" crossorigin>
<link rel="stylesheet" href="${asset('style.css')}">
<script src="${asset('lang.js')}" data-base="${base}" data-lang="${l}"></script>
${page.id === 'home' ? `<script src="${asset('vendor/lenis.js')}" defer></script>\n<script src="${asset('demo.js')}" defer></script>\n` : ''}<script src="${asset(isReset ? 'reset.js' : 'site.js')}" defer></script>
</head>
<body class="page-${page.id}">
<a class="skip" href="#main">${esc(t.common.skip)}</a>
<header class="top">
  <a class="brand" href="${href(l, 'home')}" aria-label="ASCND">${logo}<span>ASCND</span></a>
  <nav class="top__nav" aria-label="ASCND">${['help', 'privacy', 'about'].map(link).join('')}</nav>
  <nav class="langs" aria-label="${esc(t.common.language)}">${langLinks}</nav>
</header>
<main id="main" class="main main--${page.id}">
${config.draft && page.id !== 'home' && !lost ? `<p class="draft" role="note">${esc(t.common.draft)}</p>` : ''}
${body}
</main>
<footer class="foot">
  <nav aria-label="ASCND">${pages.filter((p) => p.nav).map((p) => link(p.id)).join('')}</nav>
  <p>${esc(t.common.status)} ${esc(t.common.updated)}: <time datetime="${esc(config.updated)}">${new Intl.DateTimeFormat(l, { dateStyle: 'long', timeZone: 'UTC' }).format(new Date(config.updated))}</time>.</p>
  <p>${esc(t.common.trademarks)}</p>
</footer>
</body>
</html>
`;
}

// ---- Ghi ra dist ----

rmSync(out, { recursive: true, force: true });
mkdirSync(out, { recursive: true });
cpSync(join(here, 'src'), join(out, 'assets'), { recursive: true });

for (const l of langs) {
  for (const page of pages) {
    const dir = join(out, prefix(l).slice(1), page.path.slice(1));
    mkdirSync(dir, { recursive: true });
    writeFileSync(join(dir, 'index.html'), layout(l, page, render[page.id](content[l], l)));
  }
  // Cloudflare Pages lấy 404.html gần nhất, nên /vi/… và /es/… có trang lạc đường đúng tiếng.
  writeFileSync(join(out, prefix(l).slice(1), '404.html'), layout(l, { id: 'notFound', path: '/404.html' }, render.notFound(content[l], l)));
}

// Header bảo mật (Cloudflare Pages / Netlify đọc _headers; Vercel và GitHub Pages thì không, xem README).
const resetPaths = langs.map((l) => `${base}${prefix(l)}/reset-password/*`);
const common = [
  'Strict-Transport-Security: max-age=31536000; includeSubDomains',
  'X-Content-Type-Options: nosniff',
  'X-Frame-Options: DENY',
  "Content-Security-Policy: frame-ancestors 'none'",
  'Cross-Origin-Opener-Policy: same-origin',
  'Cross-Origin-Resource-Policy: same-origin',
  'Permissions-Policy: accelerometer=(), camera=(), geolocation=(), gyroscope=(), microphone=(), payment=(), usb=()',
];
const rule = (path, lines) => `${path}\n${lines.map((x) => `  ${x}`).join('\n')}\n`;
writeFileSync(join(out, '_headers'), [
  rule(`${base}/*`, common),
  rule(`${base}/assets/font/*`, ['Cache-Control: public, max-age=31536000, immutable']),
  // Ảnh xem trước khi chia sẻ link được trang khác tải.
  rule(`${base}/assets/img/og.jpg`, ['! Cross-Origin-Resource-Policy', 'Cross-Origin-Resource-Policy: cross-origin']),
  ...resetPaths.map((p) => rule(p, ['Cache-Control: no-store', 'Referrer-Policy: no-referrer', 'X-Robots-Tag: noindex'])),
].join('\n'));
const listed = pages.filter((p) => p.id !== 'reset');
writeFileSync(join(out, 'sitemap.xml'), `<?xml version="1.0" encoding="UTF-8"?>\n<urlset xmlns="http://www.sitemaps.org/schemas/sitemap/0.9">${langs
  .flatMap((l) => listed.map((p) => `<url><loc>${siteUrl}${prefix(l)}${p.path}</loc><lastmod>${config.updated}</lastmod></url>`)).join('')}</urlset>\n`);
writeFileSync(join(out, 'robots.txt'), `User-agent: *\nAllow: /\nSitemap: ${siteUrl}/sitemap.xml\n`);
// GitHub Pages: tắt Jekyll để thư mục assets/ được phục vụ nguyên.
writeFileSync(join(out, '.nojekyll'), '');
console.log(`ASCND site → ${out} (${langs.length * pages.length} trang, base "${base || '/'}")`);
