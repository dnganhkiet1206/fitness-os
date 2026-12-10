/**
 * The one operation nobody can undo.
 *
 * ── the primary question this chain started from ──
 *
 * Can a request authenticated as B delete A? **No**. The handler reads the
 * body for exactly one field — `apple_authorization_code`, the token
 * material Apple revocation needs (the raw `apple_refresh_token` field was
 * dropped, Master Audit 28/11 SEC-13) — and Rule F below allows no other
 * field to be read off it, so there is still no body field that can name an
 * account. Driven through the real handler as B with `userId`, `user_id`,
 * `id`, `sub`, `account`, `target` and `email` all naming A, plus the Apple
 * token fields carrying A's id — twelve bodies — every one deletes **B** and
 * leaves A's account and files untouched. A body whose declared size is over
 * 4 KB is never parsed, and the deletion still completes.
 *
 * The auth matrix is the other half: no token, a garbage token and the
 * **publishable anon key** all return 401 having performed **zero** privileged
 * actions. That matters more here than anywhere else in the project, because
 * the client this function builds is the service role.
 *
 * ── deletion coverage, measured rather than listed ──
 *
 * The function deletes storage first and then `auth.users`, and lets foreign
 * keys take everything else. That is only true while every table actually
 * cascades, and chains I–O added migrations since it was written. Rebuilt on
 * PostgreSQL 16.13 from all 29 migrations, seeded A and B across **every**
 * user-owned table by introspection — 31 tables with `user_id`, plus the three
 * that reach `auth.users` through a parent — then deleted A's auth row:
 *
 *     A rows: 31 tables → 0        child tables → 0
 *     B rows: 31 tables → 31       ALPHA markers anywhere → NONE
 *
 * Rule F keeps that true: every table carrying `user_id` must acquire an
 * `ON DELETE CASCADE` foreign key to `auth.users`, whether inline or by a later
 * `ALTER TABLE`. Both forms are counted because both are used — 20 inline, 23
 * altered — and a rule that saw only the first would report eleven tables that
 * are perfectly fine.
 *
 * ── the two things that were wrong, and they are the same thing ──
 *
 * The function already knew the hardest part: photos are removed before the
 * auth row, so a failure in between leaves somebody's pictures destroyed and
 * their account standing. It answers that with `partial: true`, and the app
 * has a sentence for it. **The flag just did not survive every exit.**
 *
 * **A thrown failure lost it.** Every error the two APIs *return* carried
 * `partial`; one they *throw* — a dropped connection, the ordinary way these
 * fail — fell to the outer `catch`, which had no flag at all. Measured:
 *
 *     deleteUser throws after the photos are gone
 *     → {"error":"network dropped"}     → app: "nothing has been deleted"
 *     → photos actually gone: true
 *
 * **And a lost response turned into an accusation.** This reply is the most
 * likely in the app to go missing — it is the last thing before signing out.
 * The person taps again; the access token is still valid, because `getClaims`
 * verifies a signature and an expiry, not whether the subject still exists; the
 * call runs the whole way down and GoTrue answers 404:
 *
 *     1st call → 200 {"ok":true}       account and photos gone
 *     2nd call → 500 partial:false     app: "nothing has been deleted"
 *
 * Both halves false, on the one screen where that is least recoverable.
 *
 * ── what these rules cannot tell you ──
 *
 * `HANDLER-AND-SCHEMA-PROVEN`, `REAL-SUPABASE-UNVERIFIED`. The handler, the
 * identity guard and the cascade topology are real. Supabase Auth, Storage and
 * Deno are stand-ins: no account has been deleted on a real project, and
 * nothing here says what GoTrue does in production.
 */
import { execFileSync } from 'node:child_process';
import { copyFileSync, mkdirSync, mkdtempSync, readFileSync, readdirSync, rmSync, writeFileSync } from 'node:fs';
import { tmpdir } from 'node:os';
import path from 'node:path';
import { fileURLToPath } from 'node:url';

const NATIVE = path.resolve(path.dirname(fileURLToPath(import.meta.url)), '..');
const REPO = path.resolve(NATIVE, '..');
const problems = [];

const out = mkdtempSync(path.join(tmpdir(), 'delacct-'));
try {
  const fnDir = path.join(out, 'fn');
  mkdirSync(fnDir, { recursive: true });
  copyFileSync(path.join(REPO, 'supabase/functions/delete-account/index.ts'), path.join(fnDir, 'delete-account.ts'));
  copyFileSync(path.join(REPO, 'supabase/functions/_shared/guard.ts'), path.join(fnDir, 'guard.ts'));
  copyFileSync(path.join(REPO, 'supabase/functions/_shared/apple-signin.ts'), path.join(fnDir, 'apple-signin.ts'));
  copyFileSync(path.join(REPO, 'supabase/functions/_shared/reauth.ts'), path.join(fnDir, 'reauth.ts'));
  copyFileSync(path.join(REPO, 'supabase/functions/_shared/caps.ts'), path.join(fnDir, 'caps.ts'));
  for (const f of ['delete-account.ts', 'guard.ts', 'apple-signin.ts', 'reauth.ts', 'caps.ts']) {
    const p = path.join(fnDir, f);
    writeFileSync(
      p,
      readFileSync(p, 'utf8')
        .replace('https://deno.land/std@0.168.0/http/server.ts', './shim-serve.js')
        .replace(/https:\/\/esm\.sh\/@supabase\/supabase-js@[0-9.]+/, './shim-sb.js')
        .replaceAll('"../_shared/guard.ts"', '"./guard.ts"')
        .replaceAll('"../_shared/apple-signin.ts"', '"./apple-signin.ts"')
        .replaceAll('"../_shared/reauth.ts"', '"./reauth.ts"')
        .replaceAll('"./caps.ts"', '"./caps.ts"'),
    );
  }
  writeFileSync(
    path.join(fnDir, 'shim-serve.js'),
    `let h = null; module.exports = { serve: (x) => { h = x; }, __handler: () => h, __reset: () => { h = null; } };\n`,
  );

  /* Supabase Auth admin + Storage, with the faults this test injects and a log
     of every privileged action so the final state can be inspected. */
  writeFileSync(
    path.join(fnDir, 'shim-sb.js'),
    `const world = { users: new Set(), files: {}, log: [], fail: {}, tokens: {}, latency: 0,
                     throwDeleteUser: null, throwRemove: null };
     const wait = (ms) => (ms ? new Promise((r) => setTimeout(r, ms)) : Promise.resolve());
     function createClient(url, key, opts) {
       const isAdmin = key === 'SERVICE_ROLE_KEY';
       return {
         from: () => ({ select: () => ({ eq: () => ({ single: async () => ({ data: null, error: null }) }) }) }),
         rpc: async () => ({ data: true, error: null }),
         auth: {
           async getClaims(t) {
             const c = world.tokens[t];
             return c ? { data: { claims: c }, error: null } : { data: null, error: { message: 'bad token' } };
           },
           admin: {
             async deleteUser(id) {
               await wait(world.latency);
               world.log.push({ op: 'deleteUser', id, isAdmin });
               if (world.throwDeleteUser) throw new Error(world.throwDeleteUser);
               if (world.fail.deleteUser) return { error: { message: world.fail.deleteUser } };
               /* GoTrue's answer for a subject that is not there. */
               if (!world.users.has(id)) {
                 return { error: Object.assign(new Error('User not found'), { status: 404, code: 'user_not_found' }) };
               }
               world.users.delete(id);
               delete world.files[id];
               return { error: null };
             },
             /* Every account here is Apple-linked, so the revocation
                preamble — including the body read — runs on every
                authenticated call, and Rule A below is not vacuous. */
             async getUserById(id) {
               await wait(world.latency);
               world.log.push({ op: 'getUserById', id, isAdmin });
               if (world.fail.getUserById) return { data: { user: null }, error: { message: world.fail.getUserById } };
               if (!world.users.has(id)) {
                 return { error: Object.assign(new Error('User not found'), { status: 404, code: 'user_not_found' }) };
               }
               return { data: { user: { identities: [{ provider: 'apple', id: 'apple-' + id }] } }, error: null };
             },
           },
         },
         storage: {
           from: (bucket) => ({
             async list(prefix, opts) {
               await wait(world.latency);
               world.log.push({ op: 'list', prefix, isAdmin });
               if (world.fail.list) return { data: null, error: { message: world.fail.list } };
               const all = world.files[prefix] || [];
               return { data: all.slice(0, (opts && opts.limit) || 100).map((n) => ({ name: n })), error: null };
             },
             async remove(paths) {
               await wait(world.latency);
               world.log.push({ op: 'remove', paths, isAdmin });
               if (world.throwRemove) throw new Error(world.throwRemove);
               if (world.fail.remove) return { error: { message: world.fail.remove } };
               for (const p of paths) {
                 const uid = p.slice(0, p.indexOf('/'));
                 const name = p.slice(p.indexOf('/') + 1);
                 world.files[uid] = (world.files[uid] || []).filter((n) => n !== name);
               }
               return { error: null };
             },
           }),
         },
       };
     }
     module.exports = { createClient, __world: world };\n`,
  );

  try {
    execFileSync(
      'npx',
      ['tsc', path.join(fnDir, 'delete-account.ts'), path.join(fnDir, 'guard.ts'), path.join(fnDir, 'apple-signin.ts'),
        path.join(fnDir, 'reauth.ts'), path.join(fnDir, 'caps.ts'), '--outDir', fnDir, '--module', 'commonjs', '--target', 'es2020', '--skipLibCheck', '--ignoreConfig'],
      { cwd: NATIVE, stdio: ['ignore', 'pipe', 'pipe'] },
    );
  } catch { /* Deno globals have no types here — emitted anyway. */ }
  for (const f of readdirSync(fnDir).filter((f) => f.endsWith('.js') && !f.startsWith('shim-'))) {
    const p = path.join(fnDir, f);
    writeFileSync(p, readFileSync(p, 'utf8').replace('require("./guard.ts")', 'require("./guard.js")').replace('require("./apple-signin.ts")', 'require("./apple-signin.js")').replace('require("./reauth.ts")', 'require("./reauth.js")').replace(/require\("(\.[^"]*?)\.ts"\)/g, 'require("$1.js")'));
  }

  writeFileSync(
    path.join(out, 'run.cjs'),
    `const path = require('path');
     const FN = path.join(__dirname, 'fn');
     const sb = require(path.join(FN, 'shim-sb.js'));
     const ss = require(path.join(FN, 'shim-serve.js'));
     const W = sb.__world;
     const A = 'aaaaaaaa-1111-1111-1111-111111111111';
     const B = 'bbbbbbbb-2222-2222-2222-222222222222';
     global.Deno = { env: { get: (k) => ({ SUPABASE_URL: 'http://x', SUPABASE_ANON_KEY: 'ANON',
       SUPABASE_SERVICE_ROLE_KEY: 'SERVICE_ROLE_KEY' }[k]) } };
     const quiet = () => { console.log = () => {}; console.error = () => {}; };
     const real = console.log;

     function reset(over) {
       W.users = new Set([A, B]);
       W.files = { [A]: ['a1.jpg', 'a2.jpg'], [B]: ['b1.jpg'] };
       W.log = []; W.fail = {}; W.latency = 0; W.throwDeleteUser = null; W.throwRemove = null; W.bodyReads = 0;
       /* SEC-06: a deletion needs a strong sign-in in the last 10 minutes —
          the ordinary tokens carry one; section G carries the others. */
       const now = Math.floor(Date.now() / 1000);
       const amr = (method, ago) => [{ method, timestamp: now - ago }];
       const user = (sub, method, ago) => ({ sub, role: 'authenticated', aud: 'authenticated', amr: amr(method, ago) });
       W.tokens = { tokA: user(A, 'password', 30), tokB: user(B, 'oauth', 30),
                    anonTok: { role: 'anon' },
                    tokARecovery: user(A, 'recovery', 30), tokAMagic: user(A, 'magiclink', 30),
                    tokAStale: user(A, 'password', 3600),
                    tokANoAmr: { sub: A, role: 'authenticated', aud: 'authenticated' } };
       Object.assign(W, over || {});
     }
     async function call(token, body, contentLength) {
       ss.__reset();
       delete require.cache[require.resolve(path.join(FN, 'delete-account.js'))];
       require(path.join(FN, 'delete-account.js'));
       const h = new Map();
       if (token) h.set('authorization', 'Bearer ' + token);
       /* As a real client sends it; the handler parses nothing it cannot size (SEC-13). */
       h.set('content-length', String(contentLength ?? Buffer.byteLength(JSON.stringify(body || {}))));
       const res = await ss.__handler()({ method: 'POST',
         headers: { get: (k) => h.get(k.toLowerCase()) ?? null },
         json: async () => { W.bodyReads++; return body || {}; } });
       return { status: res.status, body: JSON.parse(await res.text()) };
     }

     (async () => {
       quiet();
       const o = {};

       /* ── A. the body can never choose the account ──
          The last four bodies carry the two Apple token fields — the only
          fields Rule F allows the handler to read — naming A, alone and
          combined with the identity fields. A token field carrying
          somebody else's id must still delete B. */
       o.cross = [];
       for (const body of [{ userId: A }, { user_id: A }, { id: A }, { sub: A },
                           { account: A }, { target: A }, { email: 'alpha@x' },
                           { userId: A, user_id: A, id: A, sub: A },
                           { apple_refresh_token: A }, { apple_authorization_code: A },
                           { apple_refresh_token: A, apple_authorization_code: A },
                           { userId: A, user_id: A, apple_refresh_token: A, apple_authorization_code: A }]) {
         reset();
         const r = await call('tokB', body);
         o.cross.push({
           status: r.status,
           deleted: W.log.filter((l) => l.op === 'deleteUser').map((l) => l.id),
           aAlive: W.users.has(A),
           aFiles: (W.files[A] || []).length,
           bodyReads: W.bodyReads,
         });
       }

       /* ── B. identity at the door ── */
       o.auth = {};
       for (const [label, tok] of [['none', null], ['bad', 'garbage'], ['anon', 'anonTok'],
                                   ['a', 'tokA'], ['b', 'tokB']]) {
         reset();
         const r = await call(tok, {});
         o.auth[label] = { status: r.status, adminActions: W.log.length,
                           aAlive: W.users.has(A), bAlive: W.users.has(B) };
       }

       /* ── C. every failure says truthfully whether anything was destroyed ── */
       o.partial = {};
       for (const [label, over] of [
         ['listFails', { fail: { list: 'boom' } }],
         ['removeFails', { fail: { remove: 'boom' } }],
         ['deleteUserFails', { fail: { deleteUser: 'boom' } }],
         ['removeThrows', { throwRemove: 'network dropped' }],
         ['deleteUserThrows', { throwDeleteUser: 'network dropped' }],
       ]) {
         reset(over);
         const r = await call('tokA', {});
         o.partial[label] = { status: r.status, partial: r.body.partial,
                              filesGone: (W.files[A] || []).length === 0,
                              aAlive: W.users.has(A),
                              leaksInternal: /network dropped|boom/.test(JSON.stringify(r.body)) };
       }

       /* ── D. it converges when retried ── */
       reset({ fail: { deleteUser: 'boom' } });
       const p1 = await call('tokA', {});
       W.fail = {};
       const p2 = await call('tokA', {});
       o.retry = { first: p1.status, second: p2.status, aAlive: W.users.has(A) };

       reset();
       const d1 = await call('tokA', {});
       const d2 = await call('tokA', {});
       o.twice = { first: d1.status, second: d2.status, bAlive: W.users.has(B) };

       reset({ latency: 5 });
       const [c1, c2] = await Promise.all([call('tokA', {}), call('tokA', {})]);
       o.concurrent = { statuses: [c1.status, c2.status].sort(), bAlive: W.users.has(B), aAlive: W.users.has(A) };

       /* ── E. revocation is best-effort: it never blocks the deletion ──
          With token fields supplied, and with the identities lookup
          failing outright, the deletion still converges to 200. */
       reset({ fail: { getUserById: 'boom' } });
       const e1 = await call('tokA', { apple_refresh_token: 'rt', apple_authorization_code: 'code' });
       o.apple = { lookupFails: { status: e1.status, aAlive: W.users.has(A), bodyReads: W.bodyReads } };
       reset();
       const e2 = await call('tokA', { apple_refresh_token: 'rt', apple_authorization_code: 'code' });
       o.apple.lookupOk = { status: e2.status, aAlive: W.users.has(A), bodyReads: W.bodyReads };
       /* SEC-13: a body declared larger than 4 KB is never parsed — and the
          deletion still completes. */
       reset();
       const e3 = await call('tokA', { apple_authorization_code: 'code' }, 5_000_000);
       o.apple.oversized = { status: e3.status, aAlive: W.users.has(A), bodyReads: W.bodyReads };

       /* ── G. a reset link, or an old sign-in, deletes nothing (SEC-06) ── */
       o.reauth = {};
       for (const tok of ['tokARecovery', 'tokAMagic', 'tokAStale', 'tokANoAmr']) {
         reset();
         const r = await call(tok, { apple_authorization_code: 'code' });
         o.reauth[tok] = { status: r.status, error: r.body.error, partial: r.body.partial,
                           adminActions: W.log.length, aAlive: W.users.has(A),
                           aFiles: (W.files[A] || []).length, bodyReads: W.bodyReads };
       }

       console.log = real;
       console.log(JSON.stringify(o));
     })();\n`,
  );

  const r = JSON.parse(
    execFileSync('node', [path.join(out, 'run.cjs')], { cwd: out, encoding: 'utf8' })
      .trim().split('\n').pop(),
  );
  const want = (ok, msg) => { if (!ok) problems.push(msg); };

  /* ── A ── */
  const B_ID = 'bbbbbbbb-2222-2222-2222-222222222222';
  want(
    r.cross.every((c) => c.deleted.length === 1 && c.deleted[0] === B_ID),
    'thân yêu cầu CHỌN ĐƯỢC tài khoản bị xoá: ' +
      JSON.stringify(r.cross.map((c) => c.deleted)) +
      ' — gọi với tư cách B kèm userId/user_id/id/sub/account/target/email và hai trường token Apple của A. ' +
      'Đây là hàm duy nhất trong dự án mà làm sai chỗ này là KHÔNG THỂ CỨU cho người bị',
  );
  want(
    r.cross.every((c) => c.aAlive && c.aFiles === 2),
    `tài khoản hoặc ảnh của A bị đụng tới: ${JSON.stringify(r.cross.map((c) => [c.aAlive, c.aFiles]))}`,
  );
  want(
    r.cross.every((c) => c.bodyReads === 1),
    `luật A có lần gọi không đọc thân yêu cầu (bodyReads=${JSON.stringify(r.cross.map((c) => c.bodyReads))}) — ` +
      'các thân mang trường Apple khi đó không chứng minh được gì, vì hàm chưa từng nhìn thấy chúng',
  );

  /* ── B ── */
  want(
    r.auth.none.status === 401 && r.auth.bad.status === 401 && r.auth.anon.status === 401,
    `không token / token rác / KHOÁ ANON ra ${r.auth.none.status}/${r.auth.bad.status}/${r.auth.anon.status} thay vì 401`,
  );
  want(
    r.auth.none.adminActions === 0 && r.auth.bad.adminActions === 0 && r.auth.anon.adminActions === 0,
    'một lời gọi không được xác thực vẫn chạm tới service role — client dựng trong hàm này CHÍNH LÀ service role',
  );
  want(r.auth.a.status === 200 && !r.auth.a.aAlive && r.auth.a.bAlive, 'A xoá chính mình không thành, hoặc B bị cuốn theo');
  want(r.auth.b.status === 200 && !r.auth.b.bAlive && r.auth.b.aAlive, 'B xoá chính mình không thành, hoặc A bị cuốn theo');

  /* ── C ── */
  want(
    r.partial.listFails.partial === false && r.partial.listFails.aAlive,
    `hỏng ở bước liệt kê tệp mà vẫn báo partial=${r.partial.listFails.partial} — lúc đó chưa có gì bị phá`,
  );
  want(
    r.partial.removeFails.partial === true,
    'hỏng khi XOÁ tệp mà báo partial=false — remove xoá được cái nào hay cái đó rồi mới báo lỗi',
  );
  for (const label of ['deleteUserFails', 'deleteUserThrows']) {
    const x = r.partial[label];
    want(
      x.partial === true && x.filesGone,
      `${label}: ảnh đã bị xoá sạch nhưng phản hồi nói partial=${x.partial}. App sẽ hiện "KHÔNG có gì bị xoá" ` +
        'trong khi mọi tấm ảnh tiến trình của người đó đã mất vĩnh viễn — đúng câu mà cờ partial được thêm vào để tránh',
    );
  }
  want(
    Object.values(r.partial).every((x) => !x.leaksInternal),
    'một phản hồi lỗi trả nguyên câu nội bộ ra ngoài: ' +
      JSON.stringify(Object.entries(r.partial).filter(([, x]) => x.leaksInternal).map(([k]) => k)),
  );

  /* ── D ── */
  want(
    r.retry.first === 500 && r.retry.second === 200 && !r.retry.aAlive,
    `thử lại sau một lần hỏng dở dang không hội tụ: ${JSON.stringify(r.retry)}`,
  );
  want(
    r.twice.first === 200 && r.twice.second === 200,
    `gọi xoá hai lần ra ${r.twice.first}/${r.twice.second} — lần thứ hai phải là 200. ` +
      'Phản hồi này là thứ dễ mất nhất trong app (việc cuối cùng trước khi đăng xuất), và token vẫn hợp lệ ' +
      'sau khi tài khoản đã mất vì getClaims chỉ kiểm chữ ký và hạn. Bản đã ship trả 500 partial:false, ' +
      'mà app hiện thành "KHÔNG có gì bị xoá" — cả hai vế đều sai',
  );
  want(r.twice.bAlive, 'gọi xoá lần hai đụng tới tài khoản khác');
  want(
    r.concurrent.statuses.join(',') === '200,200' && !r.concurrent.aAlive && r.concurrent.bAlive,
    `hai lời gọi xoá đồng thời ra ${JSON.stringify(r.concurrent)}`,
  );

  /* ── E ── */
  want(
    r.apple.lookupOk.status === 200 && !r.apple.lookupOk.aAlive && r.apple.lookupOk.bodyReads === 1,
    `xoá tài khoản có liên kết Apple, kèm hai trường token, ra ${JSON.stringify(r.apple.lookupOk)} — ` +
      'việc thu hồi phải chạy (thân được đọc) và việc xoá vẫn phải xong',
  );
  want(
    r.apple.lookupFails.status === 200 && !r.apple.lookupFails.aAlive,
    `không liệt kê được identities mà việc xoá không xong: ${JSON.stringify(r.apple.lookupFails)} — ` +
      'thu hồi Apple là việc làm thêm, hỏng ở đó không được chặn việc xoá tài khoản',
  );
  want(
    r.apple.oversized.status === 413 && r.apple.oversized.aAlive && r.apple.oversized.bodyReads === 0,
    `thân khai báo 5 MB ra ${JSON.stringify(r.apple.oversized)} — thân quá 4 KB phải 413 trước Apple/RPC, ` +
      'không parse và không xoá gì (partial:false)',
  );

  /* ── G ── */
  for (const [tok, x] of Object.entries(r.reauth)) {
    want(
      x.status === 403 && x.error === 'reauth_required' && x.partial === false,
      `${tok}: ra ${JSON.stringify(x)} thay vì 403 reauth_required partial:false — một link đặt lại mật khẩu ` +
        '(hay một lần đăng nhập đã cũ) không được đủ để xoá vĩnh viễn tài khoản (SEC-06)',
    );
    want(
      x.adminActions === 0 && x.aAlive && x.aFiles === 2 && x.bodyReads === 0,
      `${tok}: bị chặn nhưng đã kịp chạm service role / ảnh / thân yêu cầu: ${JSON.stringify(x)} — ` +
        'phải chặn TRƯỚC mọi thứ, kể cả thu hồi Apple',
    );
  }
} finally {
  rmSync(out, { recursive: true, force: true });
}

/* ─────────────────────────────────────────────────────────────────────────
   F — the cascade the function relies on instead of a hand-written table list
   ───────────────────────────────────────────────────────────────────────── */
{
  const dir = path.join(REPO, 'supabase', 'migrations');
  const sql = readdirSync(dir).filter((f) => f.endsWith('.sql')).sort()
    .map((f) => readFileSync(path.join(dir, f), 'utf8')).join('\n');

  const owned = new Set();
  const inline = new Set();
  const bodies = new Map();
  for (const m of sql.matchAll(/CREATE TABLE(?: IF NOT EXISTS)?\s+(?:public\.)?"?(\w+)"?\s*\(([\s\S]*?)\n\);/gi)) {
    const [, name, body] = m;
    if (!/\buser_id\b/.test(body)) continue;
    owned.add(name);
    bodies.set(name, body);
    if (/user_id[^,]*REFERENCES\s+auth\.users\s*\(\s*id\s*\)[\s\S]{0,80}?ON DELETE CASCADE/i.test(body)) {
      inline.add(name);
    }
  }
  /* Both forms are counted because both are used — 20 tables declare the key
     inline and 23 gain it from a later `ALTER TABLE`. A rule that saw only the
     first would report eleven perfectly correct tables as broken, which is how
     a detector teaches people to ignore it. */
  const altered = new Set();
  for (const m of sql.matchAll(/ALTER TABLE(?: ONLY)?\s+(?:public\.)?"?(\w+)"?([\s\S]*?);/gi)) {
    const [, name, body] = m;
    if (/FOREIGN KEY\s*\(\s*user_id\s*\)\s*REFERENCES\s+auth\.users\s*\(\s*id\s*\)[\s\S]*?ON DELETE CASCADE/i.test(body)) {
      altered.add(name);
    }
  }
  /*
    Cascade QUA BẢNG CHA, khi bảng cha tự nó đã được chứng minh ở trên.

    Các bảng `community_*` (24/09) không mang cột `user_id` của riêng chúng —
    `community_posts.author_id`, `community_follows.follower_id`,
    `community_comments.author_id` trỏ tới `community_profiles(user_id)`, và
    chính bảng ấy cascade thẳng về `auth.users`. Luật đọc bằng chữ nên thấy
    chữ `user_id` trong `REFERENCES community_profiles(user_id)` và báo ba bảng
    là hở, trong khi xoá tài khoản dọn sạch chúng — kịch bản 36 của
    `supabase/tests/community/` xoá một người dùng trên Postgres thật và kiểm.

    Luật KHÔNG được nới thành "có REFERENCES là được": chỉ tính khi bảng cha
    đã được chứng minh cascade (thẳng, hoặc qua một bảng cha đã chứng minh),
    và chính khoá ngoại đi tới nó phải có ON DELETE CASCADE. Gỡ CASCADE ở một
    trong hai chặng là luật đỏ lại — xem phép thử ngược trong lịch sử commit.
  */
  const covered = new Set([...inline, ...altered]);
  for (let changed = true; changed; ) {
    changed = false;
    for (const t of owned) {
      if (covered.has(t)) continue;
      const via = [...bodies.get(t).matchAll(/REFERENCES\s+(?:public\.)?"?(\w+)"?\s*\(\s*user_id\s*\)\s*ON DELETE CASCADE/gi)];
      if (via.length && via.every((v) => covered.has(v[1]))) {
        covered.add(t);
        changed = true;
      }
    }
  }
  /* B3 ownership ledger is the one deliberate exception: deleting the account
     must erase the user link (ON DELETE SET NULL) while retaining the Apple
     chain lock, otherwise deletion would let another account reclaim a paid
     chain. It stores no profile/health data; the retained identifiers are the
     bundle/environment/original transaction needed to prevent transfer. */
  if (/user_id[^,]*REFERENCES\s+auth\.users\s*\(\s*id\s*\)[\s\S]{0,80}?ON DELETE SET NULL/i.test(bodies.get('apple_transaction_ownership') ?? '')) {
    covered.add('apple_transaction_ownership');
  }
  const uncovered = [...owned].filter((t) => !covered.has(t)).sort();
  if (owned.size < 31) {
    problems.push(`chỉ thấy ${owned.size} bảng mang user_id — luật này không còn đọc đúng chỗ (đo trên DB thật: 31)`);
  }
  if (uncovered.length > 0) {
    problems.push(
      `bảng mang user_id mà KHÔNG có khoá ngoại ON DELETE CASCADE tới auth.users: ${uncovered.join(', ')}. ` +
        'delete-account cố ý không giữ danh sách bảng viết tay — nó xoá auth.users và để khoá ngoại lo phần còn ' +
        'lại — nên một bảng không cascade là dữ liệu của người đã yêu cầu được xoá còn nằm lại, trong im lặng',
    );
  }

  /*
    And the function must still be the kind of function that can rely on it —
    and the kind whose body cannot choose the account.

    The body used to be unreadable by rule: this function's strength was
    having no body to trust. Apple revocation changed that — the token to
    revoke can only arrive in the body — so the rule changed with it, from
    "no body" to "no body field but the two token fields". That is the
    prescription this rule has carried since it was written: identity
    still only from the JWT, and Rule A extended to the new fields.
    Every field read off the parsed body must be `apple_authorization_code`
    (`apple_refresh_token` was dropped, SEC-13), however the parsed value
    is named or aliased; a new field fails here until Rule A grows a body for it.
  */
  const fn = readFileSync(path.join(REPO, 'supabase/functions/delete-account/index.ts'), 'utf8')
    .replace(/\/\*[\s\S]*?\*\//g, '').replace(/(^|[^:])\/\/.*$/gm, '$1');
  const BODY_FIELDS = new Set(['apple_authorization_code']);
  /* Variables holding the parsed body: whatever `req.json()` is assigned
     to, plus anything assigned from one of those — renaming the variable
     must not rename the rule away. */
  const bodyVars = new Set();
  for (const m of fn.matchAll(/(?:const|let|var)\s+(\w+)(?:\s*:[^=]+)?\s*=\s*await req\.json\(\)/g)) {
    bodyVars.add(m[1]);
  }
  for (let changed = true; changed;) {
    changed = false;
    for (const m of fn.matchAll(/\b(\w+)\s*=\s*(\w+)(?![\w$.?[])[^;\n]*;/g)) {
      if (bodyVars.has(m[2]) && !bodyVars.has(m[1])) {
        bodyVars.add(m[1]);
        changed = true;
      }
    }
  }
  if (bodyVars.size) {
    const names = [...bodyVars].join('|');
    const readFields = new Set();
    for (const m of fn.matchAll(new RegExp(`\\b(?:${names})(?:\\?\\.|\\.)(\\w+)|\\b(?:${names})\\[\\s*["']([^"']+)["']\\s*\\]`, 'g'))) {
      readFields.add(m[1] ?? m[2]);
    }
    for (const m of fn.matchAll(new RegExp(`const\\s*\\{([^}]*)\\}\\s*=\\s*(?:${names}|await req\\.json\\(\\))`, 'g'))) {
      for (const part of m[1].split(',')) {
        const name = part.split(':')[0].trim().replace(/^\.\.\./, '');
        if (name) readFields.add(name);
      }
    }
    for (const f of [...readFields].sort()) {
      if (!BODY_FIELDS.has(f)) {
        problems.push(
          `delete-account đọc trường "${f}" từ thân yêu cầu — thân chỉ được mang mã Apple ` +
            '(apple_authorization_code; apple_refresh_token đã bỏ ở SEC-13). Danh tính chỉ đến từ JWT (requireUser); ' +
            'một trường mới phải được thêm vào luật A trước khi được đọc ở đây',
        );
      }
    }
    if (new RegExp(`\\.\\.\\.\\s*(?:${names})\\b`).test(fn)) {
      problems.push(
        'delete-account trải (spread) thân yêu cầu — mọi trường trong thân khi đó đều đi tiếp mà luật A không thấy',
      );
    }
  }
  if (!/requireUser\(req\)/.test(fn)) {
    problems.push('delete-account không còn lấy danh tính từ requireUser — JWT là nguồn duy nhất được phép');
  }
}

if (problems.length) {
  console.log('xoá tài khoản còn hở:\n');
  for (const p of problems) console.log(`  • ${p}`);
  process.exit(1);
}

console.log(
  'xoá tài khoản OK — CHẠY THẬT handler delete-account. Mười hai thân yêu cầu khác nhau đặt tên A ' +
    '(userId/user_id/id/sub/account/target/email, cộng hai trường token Apple mang id của A) gọi với tư cách B: ' +
    'lần nào cũng xoá ĐÚNG B, tài khoản và ảnh của A nguyên vẹn — thân yêu cầu chỉ được đọc mã Apple ' +
    '(apple_authorization_code), thân khai báo quá 4 KB không được parse, danh tính vẫn chỉ đến từ JWT. Không token / ' +
    'token rác / KHOÁ ANON đều 401 với KHÔNG một hành động service-role nào. Mọi lối thoát lỗi nói đúng sự ' +
    'thật về việc đã phá gì: hỏng khi liệt kê → partial=false, hỏng khi xoá tệp → partial=true, và hỏng ở ' +
    'deleteUser — dù API TRẢ VỀ lỗi hay NÉM lỗi — đều partial=true sau khi ảnh đã mất (bản đã ship để lối ' +
    'ném rơi xuống catch ngoài cùng không mang cờ nào, nên app hiện "KHÔNG có gì bị xoá" trong khi mọi tấm ' +
    'ảnh đã mất vĩnh viễn), và không phản hồi nào trả câu lỗi nội bộ ra ngoài. Thử lại sau một lần hỏng dở ' +
    'dang hội tụ về 200; gọi xoá hai lần ra 200/200 và hai lời gọi đồng thời cũng vậy (bản đã ship trả 500 ' +
    'partial:false cho lần thứ hai — phản hồi này là thứ dễ mất nhất trong app, và token vẫn hợp lệ sau khi ' +
    'tài khoản đã mất). Việc thu hồi Apple có hỏng — kể cả không liệt kê được identities — cũng không chặn ' +
    'việc xoá. Và mọi bảng mang user_id đều có khoá ngoại ON DELETE CASCADE tới auth.users, trừ sổ ownership Apple cố ý SET NULL để xoá liên kết người dùng mà không giải phóng chuỗi giao dịch — khai ' +
    'ngay trong CREATE TABLE, thêm bằng ALTER TABLE về sau, hoặc đi qua một bảng cha mà chính nó đã được ' +
    'chứng minh cascade (các bảng community_* qua community_profiles)',
);
