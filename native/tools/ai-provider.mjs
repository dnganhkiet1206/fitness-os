/**
 * Đường tới nhà cung cấp AI, CHẠY THẬT — chuyển bên, hạn giờ, và sổ token.
 *
 * ── vì sao bước này tồn tại ──
 *
 * Ba chế độ hỏng trên đường này đều IM LẶNG, và cả ba đều dễ gặp nhất đúng vào
 * ngày đổi nhà cung cấp:
 *
 *   1. Một bên TREO. `fetch` trần không có hạn giờ, nên vòng dự phòng đứng lại
 *      ở bên hỏng và bên thứ hai không bao giờ được thử. Không lỗi, không log —
 *      chỉ là một request không bao giờ xong.
 *   2. Một bên không trả `usage`. Mọi thứ chạy đúng, chỉ có `ai_usage` về 0:
 *      app phục vụ AI miễn phí và không có gì trông như hỏng.
 *   3. Một bên bỏ qua `tool_choice`. HTTP 200, thân hợp lệ, thiếu đúng thứ mình
 *      cần — và bốn tính năng trả về rỗng.
 *
 * Không cái nào bắt được bằng cách đọc mã. Nên bước này biên dịch `_shared/ai.ts`
 * và `_shared/guard.ts` ra rồi GỌI chúng, với `fetch` và `Deno.env` là đồ giả.
 *
 * ── và nó KHÔNG kiểm cái gì ──
 *
 * Không nhà cung cấp thật nào được gọi. Nó chứng minh phần logic của mình đúng
 * với một nhà cung cấp cư xử theo từng kiểu; nó không chứng minh nhà cung cấp
 * thật cư xử theo kiểu nào. Đó là việc của khói ở bản deploy.
 */
import { execFileSync } from 'node:child_process';
import { mkdtempSync, readFileSync, writeFileSync } from 'node:fs';
import { tmpdir } from 'node:os';
import path from 'node:path';
import { fileURLToPath } from 'node:url';
import { createRequire } from 'node:module';

const NATIVE = path.resolve(path.dirname(fileURLToPath(import.meta.url)), '..');
const problems = [];
const want = (ok, msg) => { if (!ok) problems.push(msg); };

/* ── biên dịch hai tệp Deno ra CommonJS ─────────────────────────────────── */
const out = mkdtempSync(path.join(tmpdir(), 'aiprov-'));
try {
  execFileSync('npx', ['tsc',
    '../supabase/functions/_shared/ai.ts', '../supabase/functions/_shared/guard.ts',
    '--ignoreConfig', '--outDir', out, '--module', 'commonjs', '--target', 'es2022',
    '--skipLibCheck', '--lib', 'es2022,dom'],
    { cwd: NATIVE, stdio: ['ignore', 'pipe', 'pipe'] });
} catch { /* Tệp Deno: `Deno` chưa khai và import là URL. tsc kêu rồi vẫn emit. */ }

for (const name of ['guard.js', 'ai.js']) {
  const p = path.join(out, name);
  writeFileSync(p, readFileSync(p, 'utf8')
    .replace(/require\("https:\/\/esm\.sh\/[^"]+"\)/g, 'require("./sb.cjs")')
    .replace(/require\("(\.[^"]*?)\.ts"\)/g, 'require("$1.js")'));
}
writeFileSync(path.join(out, 'sb.cjs'), 'module.exports = { createClient: () => ({ rpc: async (n,a) => globalThis.__accountingRpc ? globalThis.__accountingRpc(n,a) : ({ data: null, error: { message: "no accounting fake" } }) }) };');

const req = createRequire(path.join(out, 'x.cjs'));
const ENV = {};
globalThis.Deno = { env: { get: (k) => ENV[k] } };

/** Nạp lại module sau khi đổi env — `TIMEOUT_MS` đọc lúc nạp. */
const load = (name) => { delete req.cache[req.resolve(`./${name}.js`)]; return req(`./${name}.js`); };

/* ── đồ giả cho fetch ────────────────────────────────────────────────────── */
const jsonRes = (status, body) => new Response(JSON.stringify(body), {
  status, headers: { 'Content-Type': 'application/json' },
});
const sseRes = (chunks) => new Response(
  new ReadableStream({
    start(c) {
      const enc = new TextEncoder();
      for (const s of chunks) c.enqueue(enc.encode(s));
      c.close();
    },
  }),
  { status: 200, headers: { 'Content-Type': 'text/event-stream' } },
);
/*
  Một bên TREO — và nó phải treo đúng cách một `fetch` thật treo.

  Bản đầu của đồ giả này trả `new Promise(() => {})` và bỏ qua `signal`. Nó
  không mô phỏng được `fetch`: khi controller abort, `fetch` thật NÉM, còn cái
  này thì không — nên bước kiểm treo mãi và báo "unsettled top-level await"
  thay vì báo có hay không có hạn giờ. Đồ đo sai thì phép đo không nói gì cả.
*/
const never = (init) => new Promise((_, reject) => {
  init?.signal?.addEventListener('abort', () => {
    reject(Object.assign(new Error('The signal has been aborted'), { name: 'AbortError' }));
  });
});

/** Trả lời sau `ms`, nhưng vẫn ném nếu bị huỷ trước đó — như một `fetch` thật. */
const slow = (ms, make) => (init) => new Promise((resolve, reject) => {
  const t = setTimeout(() => resolve(make()), ms);
  init?.signal?.addEventListener('abort', () => {
    clearTimeout(t);
    reject(Object.assign(new Error('The signal has been aborted'), { name: 'AbortError' }));
  });
});

/*
  Một cú NÉM cũng là một kết quả.

  Cùng bài học với `within` ở dưới: bước kiểm này sinh ra để bắt một hàm ném ra
  ngoài dòng ghi sổ, nên nếu chính nó để cú ném ấy nổi lên tới đỉnh thì node in
  một stack trace và thoát — đúng, nhưng KHÔNG nói được là luật nào hỏng và vì
  sao. Một dụng cụ đo phải sống lâu hơn thứ nó đo.
*/
const settle = async (p) => { try { return await p; } catch (e) { return { __threw: e }; } };

/** Chạy một đoạn và thu lại những gì nó nói ra console.error. */
const spokenBy = async (fn) => {
  const spoke = [];
  const real = console.error;
  console.error = (...a) => spoke.push(a.map(String).join(' '));
  try { return { value: await fn(), spoke }; } finally { console.error = real; }
};

/** Một `fetch` giả trả lời theo URL. `hits` ghi lại thứ tự đã gọi. */
function fakeFetch(byUrl, hits) {
  return async (url, init) => {
    hits.push(url);
    const r = byUrl[url];
    if (typeof r === 'function') return r(init);
    return r;
  };
}

/*
  Một bước kiểm TREO là một bước kiểm không nói gì.

  Chính chế độ hỏng mà mục 2 tồn tại để bắt — không có hạn giờ — cũng làm treo
  bước kiểm này nếu nó chỉ `await`. Nó sẽ in "unsettled top-level await" và
  thoát 0, tức báo XANH cho đúng cái lỗi nó được viết ra để bắt. Nên mọi lời gọi
  ở đây chạy đua với một đồng hồ, và hết giờ là một KẾT QUẢ, không phải một
  khoảng lặng.
*/
const CAP_MS = 4000;
const within = (p, label) => Promise.race([
  p,
  new Promise((r) => setTimeout(() => r({ __stalled: label }), CAP_MS)),
]);

const A = 'https://a.test/v1/chat/completions';
const B = 'https://b.test/v1/chat/completions';
const twoProviders = () => {
  ENV.ASCND_AI_URL = A; ENV.ASCND_AI_KEY = 'ka'; ENV.ASCND_AI_MODEL = 'ma'; ENV.ASCND_AI_VISION_MODEL = 'va';
  ENV.ASCND_AI_URL_2 = B; ENV.ASCND_AI_KEY_2 = 'kb'; ENV.ASCND_AI_MODEL_2 = 'mb'; ENV.ASCND_AI_VISION_MODEL_2 = 'vb';
};
const clearEnv = () => { for (const k of Object.keys(ENV)) delete ENV[k]; };
let attemptSeq = 0;
const attemptRecorder = {
  begin: async () => `attempt-${++attemptSeq}`,
  dispatching: async () => true,
  finish: async () => {},
};

/* ═══ 1. không có nhà cung cấp nào → null, không phải một request ═══ */
{
  clearEnv();
  const hits = [];
  globalThis.fetch = fakeFetch({}, hits);
  const ai = load('ai');
  const res = await ai.callAI({ messages: [] }, { attemptRecorder });
  want(res?.kind === 'no_provider', `không cấu hình bên nào: callAI trả ${JSON.stringify(res?.kind)} — phải là no_provider (chưa gửi request nào)`);
  want(hits.length === 0, `không cấu hình bên nào mà vẫn gọi ${hits.length} request`);
}

/* ═══ 2. E2 — bên A TREO thì bên B vẫn được thử ═══ */
{
  clearEnv(); twoProviders(); ENV.ASCND_AI_TIMEOUT_MS = '150';
  const hits = [];
  globalThis.fetch = fakeFetch({ [A]: never, [B]: jsonRes(200, { ok: true }) }, hits);
  const ai = load('ai');
  const t0 = Date.now();
  const res = await within(ai.callAI({ messages: [] }, { attemptRecorder }), 'callAI');
  const ms = Date.now() - t0;
  want(!res?.__stalled, `bên A treo: callAI không trả về sau ${CAP_MS}ms — hạn giờ không cắt được, nên dự phòng không bao giờ chạy`);
  want(!res?.__stalled && res?.kind === 'response' && res.response.status === 200 && res.uncertainAttempt === true, 'bên A treo: không nhận được câu trả lời của bên B, hoặc attempt treo không bị đánh dấu uncertain');
  want(hits[0] === A && hits[1] === B, `bên A treo: thứ tự gọi là ${JSON.stringify(hits)} — phải là A rồi B`);
  want(ms < 2000, `bên A treo: mất ${ms}ms để tới bên B với hạn giờ 150ms — hạn giờ không có tác dụng`);
}

/* ═══ 3. hạn giờ KHÔNG được cắt thân đang stream ═══ */
{
  clearEnv(); twoProviders(); ENV.ASCND_AI_TIMEOUT_MS = '150';
  const hits = [];
  /* Header về ngay, thân chảy chậm hơn hạn giờ. */
  globalThis.fetch = fakeFetch({
    [A]: () => new Response(new ReadableStream({
      async start(c) {
        const enc = new TextEncoder();
        await new Promise((r) => setTimeout(r, 400));
        c.enqueue(enc.encode('data: {"choices":[{"delta":{"content":"xong"}}]}\n\n'));
        c.close();
      },
    }), { status: 200 }),
  }, hits);
  const ai = load('ai');
  const res = await within(ai.callAI({ messages: [], stream: true }, { attemptRecorder }), 'callAI-stream');
  want(!res?.__stalled, `stream: callAI không trả về sau ${CAP_MS}ms`);
  if (res?.__stalled) { console.error('đường tới nhà cung cấp AI:'); for (const p of problems) console.error(`  ✗ ${p}`); process.exit(1); }
  let body = '';
  try { body = await res.response.text(); } catch (e) { body = `NÉM: ${e}`; }
  want(body.includes('xong'), `thân stream bị cắt sau khi có header: ${body.slice(0, 80)} — hạn giờ phải tắt khi header về, nếu không nó tự ngắt một cuộc trò chuyện dài`);
}

/* ═══ 4. lỗi CỦA BÊN thì chuyển; lỗi CỦA YÊU CẦU thì không ═══ */
for (const [status, shouldFallback] of [[500, true], [402, true], [429, true], [401, true], [403, true], [400, false], [422, false]]) {
  clearEnv(); twoProviders(); ENV.ASCND_AI_TIMEOUT_MS = '2000';
  const hits = [];
  globalThis.fetch = fakeFetch({ [A]: jsonRes(status, { e: 1 }), [B]: jsonRes(200, { ok: true }) }, hits);
  const ai = load('ai');
  const res = await ai.callAI({ messages: [] }, { attemptRecorder });
  const went = hits.includes(B);
  want(went === shouldFallback,
    `bên A trả ${status}: ${went ? 'CÓ' : 'KHÔNG'} chuyển sang bên B, phải là ${shouldFallback ? 'CÓ' : 'KHÔNG'} — ` +
    (shouldFallback ? 'đây là lỗi của bên đó' : 'gửi lại đúng cái yêu cầu sai sang bên thứ hai là tiêu hai lượt cho cùng một câu trả lời'));
  want(res?.kind === 'response' && res.response.status === (shouldFallback ? 200 : status), `bên A trả ${status}: kết quả cuối là ${res?.response?.status}`);
}

/* ═══ 5. mỗi bên nhận TÊN MODEL của chính nó ═══ */
{
  clearEnv(); twoProviders(); ENV.ASCND_AI_TIMEOUT_MS = '2000';
  const seen = {};
  globalThis.fetch = async (url, init) => {
    seen[url] = JSON.parse(init.body).model;
    return url === A ? jsonRes(500, {}) : jsonRes(200, { ok: true });
  };
  const ai = load('ai');
  await ai.callAI({ messages: [] }, { attemptRecorder });
  want(seen[A] === 'ma' && seen[B] === 'mb', `model gửi đi: A=${seen[A]} B=${seen[B]} — mỗi bên phải nhận tên model của chính nó`);
  const seen2 = {};
  globalThis.fetch = async (url, init) => { seen2[url] = JSON.parse(init.body).model; return jsonRes(200, {}); };
  await load('ai').callAI({ messages: [] }, { vision: true, attemptRecorder });
  want(seen2[A] === 'va', `model ảnh gửi đi: ${seen2[A]} — phải là model thị giác của bên đó`);
}

/* ═══ 6. PHASE 3 — sổ token không được im lặng ═══ */
{
  const g = load('guard');
  const cases = [
    ['usage đầy đủ', { usage: { total_tokens: 120 } }, 120],
    ['không có usage', { choices: [] }, 0],
    ['usage rác', { usage: { total_tokens: 'nhiều' } }, 0],
    ['usage âm', { usage: { total_tokens: -5 } }, 0],
    ['null', null, 0],
  ];
  for (const [label, payload, expect] of cases) {
    want(g.tokensOf(payload) === expect, `tokensOf(${label}) ra ${g.tokensOf(payload)}, mong ${expect}`);
  }

  /* `recordTokens` với 0 phải NÓI RA, không được im lặng trả về. */
  const spoke = [];
  const realErr = console.error;
  console.error = (...a) => spoke.push(a.join(' '));
  const rpc = [];
  const fakeDb = { rpc: async (name, args) => { rpc.push([name, args]); return { data: name === 'record_ai_provider_attempt_evidence' ? 'recorded' : 'uncertain', error: null }; } };
  globalThis.__accountingRpc = fakeDb.rpc;
  await g.recordTokens(fakeDb, 'ai-coach', 0, { status: 'ok', reservationId: 'r0', userId: 'u0', kind: 'ai-coach', overage: false, reservedTokens: 0, attemptId: 'a-test' });
  console.error = realErr;
  want(rpc.length === 2 && rpc[1][0] === 'release_ai_operation' && rpc[1][1].p_outcome === 'uncertain', 'recordTokens(0) phải giữ reservation ở uncertain, không settle bịa số');
  want(spoke.some((s) => /UNMETERED/.test(s)),
    'recordTokens(0) im lặng trả về — "một lượt gọi AI vừa được phục vụ và không ai tính tiền" phải đếm được, ' +
    `log thấy: ${JSON.stringify(spoke).slice(0, 120)}`);
}

/* ═══ 7. PHASE 3 — meterStream trên bảy hình dạng dòng ═══ */
{
  const g = load('guard');
  const drain = async (chunks) => {
    const rpc = [];
    const spoke = [];
    const realErr = console.error;
    console.error = (...a) => spoke.push(a.join(' '));
    const db = { rpc: async (n, a) => { rpc.push([n, a]); return { data: n === 'record_ai_provider_attempt_evidence' ? 'recorded' : n === 'settle_ai_operation' ? 'settled' : 'uncertain', error: null }; } };
    globalThis.__accountingRpc = db.rpc;
    const body = sseRes(chunks).body;
    g.meterStream(db, 'ai-coach', body, { status: 'ok', reservationId: 'r-stream', userId: 'u0', kind: 'ai-coach', overage: false, reservedTokens: 0, attemptId: 'a-test' });
    await new Promise((r) => setTimeout(r, 60));
    console.error = realErr;
    return { rpc, spoke };
  };
  const usageChunk = 'data: {"usage":{"total_tokens":77}}\n\n';
  const textChunk = 'data: {"choices":[{"delta":{"content":"hi"}}]}\n\n';

  const ok = await drain([textChunk, usageChunk, 'data: [DONE]\n\n']);
  want(ok.rpc.length === 2 && ok.rpc[1][1].p_actual_tokens === 77,
    `dòng có usage: ghi ${JSON.stringify(ok.rpc)} — phải ghi 77 token`);

  const noUsage = await drain([textChunk, 'data: [DONE]\n\n']);
  want(noUsage.rpc.length === 2 && noUsage.rpc[1][0] === 'release_ai_operation', 'dòng KHÔNG có usage: phải uncertain, không settle bịa số');
  want(noUsage.spoke.some((s) => /UNMETERED/.test(s)),
    'dòng KHÔNG có usage kết thúc trong IM LẶNG — đó là một cuộc trò chuyện được phục vụ mà không ai tính tiền, ' +
    'và nó phải đếm được');

  const badUsage = await drain([textChunk, 'data: {"usage":{"total_tokens":"nhiều"}}\n\n']);
  want(badUsage.spoke.some((s) => /UNMETERED/.test(s)), 'usage rác cũng phải nói ra');

  const cutOff = await drain([textChunk]);
  want(cutOff.spoke.some((s) => /UNMETERED/.test(s)), 'dòng đứt giữa chừng (không [DONE], không usage) phải nói ra');

  const junk = await drain(['data: {oops\n\n', usageChunk]);
  want(junk.rpc.length === 2 && junk.rpc[1][1].p_actual_tokens === 77,
    'một chunk không parse được phải là một chunk, không phải một lỗi — usage sau đó vẫn phải đọc được');
}

/* ═══ 8. PHASE 4 — toolArgs ═══ */
{
  const g = load('guard');
  const tool = (name, args) => ({ choices: [{ message: { tool_calls: [{ function: { name, arguments: args } }] }}] });
  const cases = [
    ['đúng tên, args hợp lệ', tool('f', '{"items":[1]}'), true],
    ['danh sách rỗng nhưng hợp lệ', tool('f', '{"items":[]}'), true],
    ['không có tool call', { choices: [{ message: { content: 'xin lỗi' } }] }, false],
    ['choices rỗng', { choices: [] }, false],
    ['args không phải JSON', tool('f', '{oops'), false],
    ['args rỗng', tool('f', ''), false],
    ['args ra một mảng', tool('f', '[1,2]'), false],
    ['tên hàm khác', tool('g', '{"items":[]}'), false],
    ['null', null, false],
  ];
  for (const [label, payload, ok] of cases) {
    const got = g.toolArgs(payload, 'f');
    want((got !== null) === ok,
      `toolArgs(${label}) ra ${got === null ? 'null' : JSON.stringify(got)}, mong ${ok ? 'một object' : 'null'}`);
  }
  want(JSON.stringify(g.toolArgs(tool('f', '{"items":[]}'), 'f')) === '{"items":[]}',
    'một tool call hợp lệ có mảng RỖNG bên trong phải đi qua — "không có gợi ý nào" là câu trả lời thật, ' +
    'khác hẳn "model chưa bao giờ trả lời"');
}

/* ═══ 9. Lovable không còn ở ĐÂU trong mã server ═══

   Ngày cắt đã đến (Kiệt 28/10): production chạy Gemini bằng khoá của ASCND,
   và mặc định gateway Lovable + `LOVABLE_API_KEY` đã gỡ khỏi `_shared/ai.ts`.
   Một endpoint hay một khoá Lovable quay lại — ở bất kỳ tệp nào — sẽ lặng lẽ
   gọi một bên thứ ba không ai cấu hình. Chú thích (lịch sử) thì được phép. */
{
  const FNS = path.resolve(NATIVE, '..', 'supabase/functions');
  const { readdirSync, statSync } = await import('node:fs');
  const hits = [];
  const walk = (d) => {
    for (const e of readdirSync(d)) {
      const f = path.join(d, e);
      if (statSync(f).isDirectory()) { walk(f); continue; }
      if (!/\.ts$/.test(f)) continue;
      const src = readFileSync(f, 'utf8').replace(/\/\*[\s\S]*?\*\//g, '').replace(/(^|[^:])\/\/[^\n]*/g, '$1');
      if (/lovable/i.test(src)) hits.push(path.relative(FNS, f));
    }
  };
  walk(FNS);
  const allowed = [];
  const stray = hits.filter((h) => !allowed.includes(h));
  want(stray.length === 0,
    `Lovable còn trong mã server: ${stray.join(', ')} — mặc định Lovable đã gỡ 28/10; một endpoint hay một khoá ` +
    'Lovable quay lại sẽ lặng lẽ gọi một bên thứ ba không ai cấu hình');
}

/* ═══ 10. một thân KHÔNG PHẢI JSON trên 200 vẫn phải vào sổ ═══

   Cặp `await res.json()` rồi `recordTokens` từng đứng rời nhau ở năm function,
   và `res.json()` NÉM khi bên kia trả 200 kèm một trang HTML của proxy hay một
   thân rỗng. Cú ném ấy nhảy qua dòng ghi sổ: lượt gọi đã tiêu tiền, `ai_usage`
   trống, và trong log nó chỉ là `ai_failed` — trông y hệt một lỗi mạng. */
{
  const g = load('guard');
  const rpc = [];
  const db = { rpc: async (n, a) => { rpc.push([n, a]); return { data: n === 'record_ai_provider_attempt_evidence' ? 'recorded' : n === 'settle_ai_operation' ? 'settled' : 'uncertain', error: null }; } };
  globalThis.__accountingRpc = db.rpc;
  const reservation = { status: 'ok', reservationId: 'r-payload', userId: 'u0', kind: 'scan-food', overage: false, reservedTokens: 0, attemptId: 'a-test' };

  const good = await spokenBy(() => settle(g.aiPayload(db, 'scan-food',
    jsonRes(200, { usage: { total_tokens: 42 }, choices: [] }), reservation)));
  want(good.value && !good.value.__threw && good.value.usage.total_tokens === 42, 'aiPayload: thân JSON hợp lệ phải đi qua nguyên vẹn');
  want(rpc.length === 2 && rpc[1][1].p_actual_tokens === 42, `aiPayload: ghi ${JSON.stringify(rpc)} — phải ghi 42 token`);

  for (const [label, res] of [
    ['trang HTML của proxy', new Response('<html>502</html>', { status: 200, headers: { 'Content-Type': 'text/html' } })],
    ['thân rỗng', new Response('', { status: 200, headers: { 'Content-Type': 'application/json' } })],
    ['JSON cụt', new Response('{"choices":', { status: 200, headers: { 'Content-Type': 'application/json' } })],
  ]) {
    const before = rpc.length;
    const r = await spokenBy(() => settle(g.aiPayload(db, 'scan-food', res, reservation)));
    want(r.value === null,
      r.value?.__threw
        ? `aiPayload(${label}): NÉM \`${r.value.__threw}\` — cú ném ấy nhảy qua dòng ghi sổ ở chỗ gọi, `
          + 'nên lượt gọi đã tiêu tiền không để lại dòng nào và hiện ra là một 500 giống hệt lỗi mạng'
        : `aiPayload(${label}): trả ${JSON.stringify(r.value)} — phải là null`);
    want(rpc.length === before + 2 && rpc[rpc.length - 1][0] === 'release_ai_operation', `aiPayload(${label}): phải uncertain, không settle bịa số cho một thân không đọc được`);
    want(r.spoke.some((x) => /UNMETERED/.test(x)),
      `aiPayload(${label}): kết thúc trong IM LẶNG. Lượt này đã được nhà cung cấp phục vụ và tính tiền; ` +
      `không có dòng nào thì nó lẫn vào lỗi mạng. Log thấy: ${JSON.stringify(r.spoke).slice(0, 140)}`);
  }
}

/* ═══ 11. một ASCND_AI_TIMEOUT_MS gõ sai không được tắt AI trong im lặng ═══

   `Number("")` là 0 và `Number("20s")` là NaN; `setTimeout` quy cả hai về 0.
   Nên một secret gõ sai huỷ MỌI request trước khi nó rời máy, ở cả sáu
   function — và nó không trông như lỗi cấu hình, nó trông như mạng hỏng. */
for (const bad of ['', '20s', '0', '-5', 'null']) {
  clearEnv();
  ENV.ASCND_AI_URL = A; ENV.ASCND_AI_KEY = 'ka'; ENV.ASCND_AI_TIMEOUT_MS = bad;
  const hits = [];
  globalThis.fetch = fakeFetch({ [A]: slow(60, () => jsonRes(200, { ok: true })) }, hits);
  const r = await spokenBy(() => within(load('ai').callAI({ messages: [] }, { attemptRecorder }), 'timeout-bad'));
  const res = r.value;
  want(!res?.__stalled && res?.kind === 'response' && res.response.status === 200,
    `ASCND_AI_TIMEOUT_MS=${JSON.stringify(bad)}: callAI trả ${res?.__stalled ? 'TREO' : String(res?.response?.status)} ` +
    '— một giá trị không đọc được phải rơi về 20000, chứ không phải về 0 (huỷ mọi request trước khi gửi)');
  want(r.spoke.some((x) => /ASCND_AI_TIMEOUT_MS/.test(x)),
    `ASCND_AI_TIMEOUT_MS=${JSON.stringify(bad)}: bị bỏ qua trong im lặng — một secret gõ sai phải hỏng ở chỗ nó được gõ`);
}
{
  /* …và một giá trị ĐÚNG vẫn phải được tôn trọng, nếu không thì "sửa" ở trên
     chỉ là bỏ hẳn hạn giờ đi. */
  clearEnv();
  ENV.ASCND_AI_URL = A; ENV.ASCND_AI_KEY = 'ka'; ENV.ASCND_AI_TIMEOUT_MS = '80';
  const hits = [];
  globalThis.fetch = fakeFetch({ [A]: slow(600, () => jsonRes(200, { ok: true })) }, hits);
  const res = await within(load('ai').callAI({ messages: [] }, { attemptRecorder }), 'timeout-good');
  want(!res?.__stalled && res?.kind === 'unreachable',
    `ASCND_AI_TIMEOUT_MS=80 với một bên trả lời sau 600ms: kết quả ${res?.__stalled ? 'TREO' : JSON.stringify(res?.kind)} — phải là unreachable (hết giờ sau khi đã gửi, có thể đã bị tính tiền)`);
}

/* ═══ 12. chỉ `_shared/ai.ts` được biết endpoint, khoá và tên model ═══

   Bốn hàm `aiUrl`/`aiKey`/`aiModel`/`aiVisionModel` từng được import vào cả sáu
   function và không dùng ở đâu cả. Vô hại hôm nay — nhưng chúng là đúng những
   cái tên mà một bản sửa vội sẽ với tay tới ("chỉ log cái URL ra xem"), và
   `aiUrl()` mặc định vẫn trỏ về Lovable. Một import chết là một cái móc sẵn. */
{
  const FNS = path.resolve(NATIVE, '..', 'supabase/functions');
  const { readdirSync, statSync } = await import('node:fs');
  const stray = [];
  const walk = (d) => {
    for (const e of readdirSync(d)) {
      const f = path.join(d, e);
      if (statSync(f).isDirectory()) { walk(f); continue; }
      if (!/\.ts$/.test(f)) continue;
      const rel = path.relative(FNS, f);
      if (rel === '_shared/ai.ts') continue;
      const src = readFileSync(f, 'utf8');
      const bad = ['aiUrl', 'aiKey', 'aiModel', 'aiVisionModel'].filter((n) => new RegExp(`\\b${n}\\b`).test(src));
      if (bad.length) stray.push(`${rel} (${bad.join(', ')})`);
    }
  };
  walk(FNS);
  want(stray.length === 0,
    `endpoint/khoá/tên model được nhắc ngoài \`_shared/ai.ts\`: ${stray.join('; ')} — ` +
    'cả sáu function chỉ cần `callAI`; mọi cái tên khác là một đường vòng quanh lớp gom lại, ' +
    'và `aiUrl()` mặc định vẫn là gateway cũ');
}

/* ═══ 13. không `!` nào trên thân của một response ═══

   `response.body!` đọc ra là "một 2xx thì luôn có thân", và HTTP không hứa thế:
   204 và 205 có `ok === true` và `body === null`. `.tee()` trên null NÉM, cú ném
   rơi vào `catch` ngoài cùng thành một 500 — và nhánh đếm token không bao giờ
   chạy, nên lượt gọi ấy không để lại cả một dòng UNMETERED.

   Luật này tĩnh vì thứ nó cấm là tĩnh: một dấu `!` là một lời hứa viết trong mã
   chứ không phải một hành vi lúc chạy. */
{
  const FNS = path.resolve(NATIVE, '..', 'supabase/functions');
  const { readdirSync, statSync } = await import('node:fs');
  const bangs = [];
  const walk = (d) => {
    for (const e of readdirSync(d)) {
      const f = path.join(d, e);
      if (statSync(f).isDirectory()) { walk(f); continue; }
      if (!/\.ts$/.test(f)) continue;
      /* Bóc comment mà GIỮ NGUYÊN số dòng — một khối bị xoá hẳn thì mọi số dòng
         sau nó lệch, và một bước kiểm chỉ sai chỗ thì tệ hơn là không chỉ. */
      const src = readFileSync(f, 'utf8')
        .replace(/\/\*[\s\S]*?\*\//g, (m) => m.replace(/[^\n]/g, ' '))
        .replace(/(^|[^:])\/\/[^\n]*/g, '$1');
      src.split('\n').forEach((line, i) => {
        if (/\b\w*[Rr]es(ponse)?\??\.body!/.test(line)) bangs.push(`${path.relative(FNS, f)}:${i + 1}`);
      });
    }
  };
  walk(FNS);
  want(bangs.length === 0,
    `\`.body!\` trên một response: ${bangs.join(', ')} — một 204 có ok===true và body===null, nên \`!\` ở đó ` +
    'là một TypeError chờ sẵn, và nó nổ TRƯỚC nhánh đếm token');
}

/* ═══ 14. cấu hình làm dở phải NÓI RA, và không có mặc định ═══

   Từ 28/10 không còn mặc định: bên thứ nhất cần CẢ `ASCND_AI_KEY` lẫn
   `ASCND_AI_URL`. Thiếu một trong hai thì bên ấy bị bỏ — và điều đó phải hiện
   ở log lúc khởi động, không chỉ là "AI chưa sẵn sàng" ở đầu kia. */
{
  clearEnv();
  ENV.ASCND_AI_KEY = 'k-moi';
  const lech = await spokenBy(async () => load('ai'));
  want(lech.spoke.some((x) => /ASCND_AI_URL/.test(x)),
    'đặt ASCND_AI_KEY mà không đặt ASCND_AI_URL: không có cảnh báo nào. Khoá mới sẽ đi tới gateway cũ, ' +
    `và nó chỉ hiện ra là một chuỗi 401 rồi tụt xuống bên dự phòng. Log thấy: ${JSON.stringify(lech.spoke)}`);

  clearEnv();
  ENV.ASCND_AI_KEY = 'k-moi'; ENV.ASCND_AI_URL = A;
  const du = await spokenBy(async () => load('ai'));
  want(!du.spoke.some((x) => /ASCND_AI_URL/.test(x)),
    `đặt đủ cả hai mà vẫn cảnh báo: ${JSON.stringify(du.spoke)} — một cảnh báo kêu cả lúc đúng thì không ai đọc nó nữa`);

  clearEnv();
  ENV.ASCND_AI_URL = A;
  const thieuKhoa = await spokenBy(async () => load('ai'));
  want(thieuKhoa.spoke.some((x) => /ASCND_AI_KEY/.test(x)),
    `đặt ASCND_AI_URL mà không đặt ASCND_AI_KEY: không có cảnh báo nào. Log thấy: ${JSON.stringify(thieuKhoa.spoke)}`);

  clearEnv();
  ENV.LOVABLE_API_KEY = 'k-cu';
  want(load('ai').providers().length === 0,
    'chỉ có LOVABLE_API_KEY mà vẫn có bên AI — mặc định Lovable đã gỡ 28/10, khoá cũ không được tự bật lại');

  clearEnv();
  ENV.ASCND_AI_KEY = 'k-moi';
  want(load('ai').providers().length === 0,
    'có ASCND_AI_KEY mà không có ASCND_AI_URL vẫn có bên AI — không còn endpoint mặc định, bên ấy phải bị bỏ');
}

if (problems.length) {
  console.error('đường tới nhà cung cấp AI:');
  for (const p of problems) console.error(`  ✗ ${p}`);
  process.exit(1);
}
console.log(
  'đường tới nhà cung cấp AI OK — CHẠY THẬT callAI/meterStream/recordTokens/toolArgs với fetch và Deno.env giả. ' +
  'Không bên nào cấu hình thì trả null và KHÔNG gửi request nào. Bên A TREO thì hạn giờ cắt và bên B vẫn được ' +
  'thử (bản không có hạn giờ đứng lại mãi ở bên A, nên dự phòng chưa từng chạy được cho chế độ hỏng dễ gặp ' +
  'nhất). Hạn giờ tắt khi header về, nên một thân stream chậm hơn hạn giờ vẫn chảy trọn — bao cả request thì ' +
  'nó tự ngắt một cuộc trò chuyện dài. 402/429/401/403/5xx chuyển bên; 400/422 thì không. Mỗi bên nhận tên ' +
  'model của chính nó, kể cả model thị giác. Sổ token: usage thiếu, rác, âm, hay dòng đứt giữa chừng đều KHÔNG ' +
  'ghi số bịa và đều nói ra UNMETERED — im lặng ở đó nghĩa là một lượt AI được phục vụ mà không ai tính tiền. ' +
  'toolArgs từ chối chín hình dạng không dùng được và vẫn cho một mảng rỗng hợp lệ đi qua. Một thân 200 KHÔNG phải JSON (trang HTML của proxy, thân rỗng, JSON cụt) trả null và nói UNMETERED thay vì ném qua dòng ghi sổ. Một ASCND_AI_TIMEOUT_MS gõ sai (rỗng, "20s", 0, âm) rơi về 20000 và NÓI RA, chứ không quy về 0 và huỷ mọi request trước khi gửi; một giá trị đúng thì vẫn cắt. Và ngoài `_shared/ai.ts` không tệp nào nhắc tới endpoint, khoá hay tên model',
);
