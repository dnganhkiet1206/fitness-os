// The try-it demo on the landing page: ASCND's own training screens, drawn in HTML and driven by one small state.
// Nothing is stored or sent. `build.mjs` runs the same views in Node, so the page shows the cards without JavaScript too.
// Every string comes from the app's Localizable.xcstrings: build.mjs collects the keys passed to t() below.
//
// Bản dùng thử trên trang chủ: các màn tập của app vẽ bằng HTML, chung một trạng thái. Không lưu, không gửi gì.
(function (root) {
  'use strict';
  var REST = 90, GOAL = 540, TIER = 420;

  // Lần trước 80 kg × 5; `first` là mức nâng tối đa ước tính của buổi đầu trong 90 ngày.
  var fresh = function () {
    var lift = function (name, pose, kg, reps, first, muscle) {
      return { name: name, pose: pose, muscle: muscle, kg: kg, reps: reps, last: { kg: kg, reps: reps }, first: first, sets: [null, null] };
    };
    return {
      screen: 'today', lifts: [lift('Squat', 'legs', 80, 5, 70, 0), lift('Bench Press', 'chest', 60, 5, 54, 1), lift('Barbell Row', 'back', 55, 8, 57, 2)],
      at: 0, left: REST, total: REST, paused: false, just: null, sore: null, more: false, light: false, off: false, gains: 439, earned: 0, trained: false,
    };
  };

  var max = function (kg, reps) { return kg * (1 + reps / 30); }; // Epley, như app
  var all = function (s) { return s.lifts.reduce(function (n, x) { return n + x.sets.length; }, 0); };
  var did = function (s) { return s.lifts.reduce(function (n, x) { return n + x.sets.filter(Boolean).length; }, 0); };
  var open = function (x) { return x.sets.indexOf(null); };
  var next = function (s) { // bài đang đứng còn set thì tập tiếp, không thì bài còn dở gần nhất
    if (open(s.lifts[s.at]) >= 0) return s.at;
    for (var k = 0; k < s.lifts.length; k++) if (open(s.lifts[k]) >= 0) return k;
    return -1;
  };
  var best = function (x) { return x.sets.filter(Boolean).reduce(function (m, y) { return Math.max(m, max(y.kg, y.reps)); }, max(x.last.kg, x.last.reps)); };
  var clock = function (n) { return n >= 60 ? Math.floor(n / 60) + ':' + ('0' + n % 60).slice(-2) : n + 's'; };

  var glyph = {
    down: '<path d="m6 9.5 6 6 6-6"/>', right: '<path d="m9.5 6 6 6-6 6"/>', minus: '<path d="M6 12h12"/>', plus: '<path d="M12 6v12M6 12h12"/>',
    back: '<path d="M9 6 4.5 10.5 9 15M5 10.5h9a5 5 0 0 1 0 10h-2"/>', up: '<path d="M7 17 17 7M9 7h8v8"/>', tick: '<path d="m5.5 12.5 4.5 4.5 8.5-9.5"/>',
    pause: '<path d="M9 7v10M15 7v10" stroke-width="3.4"/>', play: '<path d="M9 6.5v11l9-5.5z" fill="currentColor"/>', timer: '<circle cx="12" cy="13" r="7.5"/><path d="M12 9v4l2.5 2M9.5 2.8h5"/>',
    home: '<path d="M4 11 12 4l8 7v8.2a1.3 1.3 0 0 1-1.3 1.3H5.3A1.3 1.3 0 0 1 4 19.2z"/><path d="M9.5 20.5V15h5v5.5"/>', trend: '<path d="M4 4v16h16M7 15l4-4.500 3 2.500 5-6M15.500 7H19v3.500"/>',
    bar: '<path d="M3 12h18M6.500 7.500v9M17.500 7.500v9M4 9.500v5M20 9.500v5"/>',
  };
  var svg = function (k) { return '<svg class="g" viewBox="0 0 24 24" aria-hidden="true">' + glyph[k] + '</svg>'; };

  // `env`: strings, language, asset folder.
  function kit(env) {
    var esc = function (x) { return String(x).replace(/[&<>"]/g, function (c) { return { '&': '&amp;', '<': '&lt;', '>': '&gt;', '"': '&quot;' }[c]; }); };
    var num = new Intl.NumberFormat(env.lang, { maximumFractionDigits: 1 });
    var n = function (v) { return num.format(v); };
    var t = function (key) {
      var a = arguments, at = 0;
      return env.text[key].replace(/%(?:(\d)\$)?(?:@|lld)/g, function (_, k) { return a[k ? +k : ++at]; }).replace(/%%/g, '%');
    };
    var btn = function (act, cls, html, label, arg) {
      return '<button type="button" class="' + cls + '" data-act="' + act + '"' + (arg === undefined ? '' : ' data-arg="' + arg + '"') + (label ? ' aria-label="' + esc(label) + '"' : '') + '>' + html + '</button>';
    };
    var bar = function (share) { return '<span class="u-bar"><i data-w="' + Math.round(Math.max(0, Math.min(1, share)) * 1000) / 10 + '"></i></span>'; };
    var muscle = function (x) { return [t('muscle.legs'), t('muscle.chest'), t('muscle.back')][x.muscle]; };
    var load = function (v) { return n(v.kg) + ' kg × ' + v.reps; };
    var img = function (name, cls, w, h) { return '<img class="' + cls + '" src="' + env.art + name + '.webp" width="' + w + '" height="' + h + '" alt="" decoding="async">'; };
    // Hơn lần trước bao nhiêu, và câu kỷ lục của app.
    var beat = function (x, y) {
      var dk = y.kg - x.last.kg, dr = y.reps - x.last.reps, pr = max(y.kg, y.reps) > max(x.last.kg, x.last.reps) + 1e-6;
      return {
        pr: pr,
        line: !pr ? '' : dk > 0 ? t('pr.weight %@ %@ %@ %@', x.name, n(y.kg), 'kg', n(x.last.kg)) : t('pr.reps.other %@ %lld %@ %@ %@', x.name, y.reps, n(y.kg), 'kg', x.last.reps),
        delta: dk ? (dk > 0 ? '+' : '−') + n(Math.abs(dk)) + ' kg' : dr ? (dr > 0 ? '+' : '−') + Math.abs(dr) + (Math.abs(dr) === 1 ? ' rep' : ' reps') : t('strength.same'),
      };
    };

    var V = {
      rank: function (s) {
        var left = GOAL - s.gains, more = Math.max(1, Math.ceil(left / 10));
        return '<div class="u-rank">' + img('rank', 'u-rank__badge', 168, 168) + '<div><small>Koa</small><b>Lifter III · ' + s.gains + ' Gains</b>' + bar((s.gains - TIER) / (GOAL - TIER))
          + '<small>' + esc(t('koa.tier.next %lld %@ %@', left, 'Swole', t('koa.tier.sessions.other %lld', more))) + '</small></div></div>';
      },

      plan: function (s) {
        if (s.trained) {
          return '<div class="u-card u-plan"><p class="u-eyebrow">' + esc(t('dp.eyebrow.done')) + '</p><h3>Full Body A</h3><p class="u-dim">' + esc(t('koa.reaction.gains %lld', s.earned)) + '</p>'
            + btn('tab', 'u-main', esc(t('tab.progress')), '', 'progress') + '</div>';
        }
        if (s.off) {
          return '<div class="u-card u-plan"><p class="u-eyebrow">' + esc(t('dp.eyebrow.rest')) + '</p><h3>' + esc(t('rest.recover.title')) + '</h3><p class="u-dim">' + esc(t('rest.lead')) + '</p>'
            + btn('keep', 'u-main', esc(t('dp.alt.keepPlan'))) + '</div>';
        }
        var x = s.lifts[0], begun = did(s) > 0;
        return '<div class="u-stack"><div class="u-card u-plan"><p class="u-eyebrow">' + esc(begun ? t('dp.eyebrow.resume') : t('dp.eyebrow.today')) + '</p><h3>Full Body A · ' + esc(t('today.minutes %lld', s.light ? 8 : 15)) + '</h3>'
          + btn('start', 'u-main', esc(t('today.start')))
          + btn('more', 'u-quiet', esc(t('dp.more')) + svg('down'))
          + (s.more ? '<div class="u-options">' + btn('light', 'u-option' + (s.light ? ' is-on' : ''), esc(s.light ? t('dp.alt.fullSession') : t('dp.alt.lighter'))) + btn('off', 'u-option', esc(t('dp.alt.rest'))) + '</div>' : '')
          + '</div><div class="u-peek"><b>↑ ' + x.name + ' ' + n(x.last.kg) + ' kg × ' + (x.last.reps + 1) + '</b><span>' + esc(t('ov.peek.more %lld', 1)) + '</span></div></div>';
      },

      sore: function (s) {
        var names = [t('today.sore.fine'), t('today.sore.light'), t('today.sore.moderate'), t('today.sore.high')];
        var note = s.sore === null ? '' : [t('today.sore.fineDone'), t('today.sore.lightNote'), t('today.sore.counted'), t('today.sore.highNote')][s.sore];
        return '<div class="u-card u-sore"><p><b>' + esc(t('today.sore.title')) + '</b></p><div class="u-four">'
          + names.map(function (x, k) { return btn('sore', 'u-chip' + (s.sore === k ? ' is-on' : ''), esc(x), '', k); }).join('') + '</div>' + (note ? '<p class="u-dim" role="status">' + esc(note) + '</p>' : '') + '</div>';
      },

      // Thẻ tập trong "Hôm nay của bạn", tranh của app.
      day: function (s) {
        return '<h4>' + esc(t('day.card.title')) + '</h4>' + btn('start', 'u-card u-day', img('day-workout', 'u-day__art', 638, 384) + '<span><small>' + esc(t('ps.g.training')) + '</small><b>Full Body A</b><small>' + did(s) + '/' + all(s) + ' ' + esc(t('koa.reaction.sets')) + '</small></span>');
      },

      set: function (s) {
        var x = s.lifts[s.at], k = open(x), up = Math.round((max(x.kg, x.reps) / max(x.last.kg, x.last.reps) - 1) * 100);
        var dial = function (what, value, unit) {
          return '<div class="u-dial u-dial--' + what + '"><p><output>' + value + '</output><span>' + unit + '</span></p><div>' + btn(what, 'u-step', svg('minus'), '− ' + unit, -1) + btn(what, 'u-step', svg('plus'), '+ ' + unit, 1) + '</div></div>';
        };
        return '<div class="u-card u-set">' + img('pose-' + x.pose, 'u-set__body', 640, 640)
          + '<h3>' + x.name + '</h3><p class="u-dim">' + esc(muscle(x)) + ' · ' + esc(env.barbell) + '</p>'
          + '<ol class="u-sets">' + x.sets.map(function (y, i) {
            return '<li class="' + (y ? 'is-done' : i === k ? 'is-now' : '') + '"><b>' + (i === k ? esc(t('ws.edit.setNumber %lld', i + 1)) : y ? n(y.kg) + ' × ' + y.reps : n(x.kg) + ' × ' + x.reps) + '</b><small>'
              + (i === k ? esc(t('ws.strip.now')) : y ? svg('tick') : esc(t('ws.edit.setNumber %lld', i + 1))) + '</small></li>';
          }).join('') + '</ol>'
          + '<div class="u-dials">' + dial('kg', n(x.kg), 'kg') + dial('reps', x.reps, 'reps') + '</div>'
          + '<p class="u-last">' + svg('back') + '<span>' + esc(t('xi.lastTime %@', load(x.last) + ' reps')) + '</span>' + (up ? '<b class="' + (up > 0 ? 'is-up' : '') + '">' + (up > 0 ? '+' : '−') + Math.abs(up) + '%' + (up > 0 ? svg('up') : '') + '</b>' : '') + '</p>'
          + btn('log', 'u-main u-main--coral', esc(t('ws.doneSet'))) + '</div>';
      },

      queue: function (s) {
        return '<h4>' + esc(t('ws.queue')) + '</h4><div class="u-card u-list">' + s.lifts.map(function (x, k) {
          var d = x.sets.filter(Boolean).length, full = d === x.sets.length;
          return btn('pick', 'u-row' + (k === s.at ? ' is-on' : ''), '<i>' + (full ? svg('tick') : k + 1) + '</i><span>' + x.name + '</span><small>' + d + '/' + x.sets.length + '</small>', '', k);
        }).join('') + '</div>';
      },

      // `still`: thẻ trên trang, đồng hồ đứng yên.
      rest: function (s, still) {
        var j = s.just || { lift: 0, set: { kg: 82.5, reps: 5 } }, x = s.lifts[j.lift], r = beat(x, j.set), k = next(s);
        if (k < 0) k = 0;
        var y = s.lifts[k], at = still && !s.just ? 1 : Math.max(0, open(y)), left = still ? Math.min(s.left, 86) : s.left;
        var up = still && !s.just ? j.set : y;
        return '<div class="u-rest"><p class="u-rest__what">' + x.name + ' · ' + load(j.set) + '</p>' + (r.pr ? '<p class="u-pill">' + esc(r.line) + '</p>' : '')
          + '<dl class="u-three"><div><dt>' + esc(t('koa.rest.card.load')) + '</dt><dd>' + n(j.set.kg) + ' kg</dd></div><div><dt>' + esc(t('koa.rest.card.reps')) + '</dt><dd>' + j.set.reps + '</dd></div><div class="' + (r.pr ? 'is-up' : '') + '"><dt>' + esc(t('koa.rest.card.vsLast')) + '</dt><dd>' + esc(r.delta) + '</dd></div></dl>'
          + '<div class="u-koa">' + (still ? '' : img('koa-rest-tired', 'u-koa__tired', 720, 900)) + img(r.pr && !still ? 'koa-rest-record' : 'koa-rest-calm', 'u-koa__after', 720, 900) + '</div>'
          + '<div class="u-clock">' + btn('less', 'u-step', '−15s') + '<div><output data-clock>' + clock(left) + '</output><span class="u-bar u-bar--coral"><i data-left data-w="' + left / s.total * 100 + '"></i></span></div>' + btn('plus', 'u-step', '+15s')
          + btn('pause', 'u-step', svg(s.paused ? 'play' : 'pause'), s.paused ? t('workout.rest.resume') : t('workout.rest.pause'))
          + btn('go', 'u-next', '<b>' + esc(t('koa.rest.startNext')) + '</b><small>' + y.name + ' · ' + esc(t('ws.edit.setNumber %lld', at + 1)) + '/' + y.sets.length + ' · ' + load(up) + '</small>') + '</div></div>';
      },

      finish: function (s) {
        var won = [], kg = 0, lifts = 0;
        s.lifts.forEach(function (x) {
          var d = x.sets.filter(Boolean);
          if (d.length) lifts++;
          d.forEach(function (y) { kg += y.kg * y.reps; });
          var top = d.reduce(function (m, y) { return !m || max(y.kg, y.reps) > max(m.kg, m.reps) ? y : m; }, null);
          if (top && beat(x, top).pr) won.push(beat(x, top).line);
        });
        return '<div class="u-finish"><h3>' + esc(won.length ? t('koa.reaction.record') : t('koa.reaction.done')) + '</h3><p class="u-dim">Full Body A</p>'
          + won.slice(0, 2).map(function (x) { return '<p class="u-pill">' + esc(x) + '</p>'; }).join('')
          + '<div class="u-koa">' + img(won.length ? 'koa-rest-record' : 'koa-rest-calm', 'u-koa__after', 720, 900) + '</div>'
          + '<dl class="u-three"><div><dt>' + esc(t('koa.reaction.volume')) + '</dt><dd>' + n(kg) + ' kg</dd></div><div><dt>' + esc(t('koa.reaction.sets')) + '</dt><dd>' + did(s) + '</dd></div><div><dt>' + esc(t('koa.reaction.exercises')) + '</dt><dd>' + lifts + '</dd></div></dl>'
          + '<p class="u-gains">' + esc(t('koa.reaction.gains %lld', s.earned)) + '</p>'
          + btn('tab', 'u-main', esc(t('tab.progress')), '', 'progress') + btn('tab', 'u-quiet', esc(t('summary.backToToday')), '', 'today') + '</div>';
      },

      gains: function (s) {
        var up = s.lifts.map(function (x) { return Math.round((best(x) / x.first - 1) * 100); });
        var mean = Math.round(up.reduce(function (a, b) { return a + b; }, 0) / up.length);
        return '<div class="u-card u-gains-card"><div class="u-gains-card__top"><i>' + svg('bar') + '</i><div><strong>+' + mean + '%</strong><p class="u-dim">' + esc(t('strength.change')) + '</p></div></div><dl>'
          + s.lifts.map(function (x, k) { return '<div><dt>' + x.name + '</dt><dd>' + n(Math.round(best(x))) + ' kg <b>+' + up[k] + '%</b></dd></div>'; }).join('') + '</dl></div>';
      },

      // Chữ A của trang Tiến bộ: sáu mảng, mức tô là phần đã đạt trong bảy ngày.
      letter: function (s) {
        var parts = [
          ['M357 267V371H270L313 297Q327 267 357 267Z', 267, 371, 0.7, '#ff9230'], ['M362 267V371H449L405 297Q392 267 362 267Z', 267, 371, 0.93, '#b96bff'],
          ['M266 377H348L292 472H212Z', 377, 472, 0.7, '#00c98a'], ['M371 377H453L507 472H427Z', 377, 472, 0, '#8a8a8e'],
          ['M209 477H289L252 540Q225 586 160 587 146 586 152 573Z', 477, 587, (s.trained ? 4 : 3) / 7, '#f2636b'], ['M430 477H510L567 573Q573 586 559 587 494 586 467 540Z', 477, 587, 1, '#7f9cc8'],
        ];
        return '<svg class="u-letter" viewBox="140 258 440 338" aria-hidden="true"><defs>' + parts.map(function (p, k) { return '<clipPath id="u-a' + k + '"><path d="' + p[0] + '"/></clipPath>'; }).join('') + '</defs>'
          + parts.map(function (p, k) { var h = (p[2] - p[1]) * p[3]; return '<path d="' + p[0] + '" fill="' + p[4] + '" opacity=".25"/><rect clip-path="url(#u-a' + k + ')" x="140" width="440" y="' + (p[2] - h) + '" height="' + h + '" fill="' + p[4] + '"/>'; }).join('') + '</svg>';
      },

      tabs: function (s) {
        return '<nav class="u-tabs">' + [['today', 'home', t('tab.today')], ['progress', 'trend', t('tab.progress')]].map(function (x) {
          return '<button type="button" data-act="tab" data-arg="' + x[0] + '" aria-label="' + esc(x[2]) + '"' + (s.screen === x[0] ? ' aria-current="page"' : '') + '>' + svg(x[1]) + '</button>';
        }).join('') + '</nav>';
      },

      screen: function (s) {
        if (s.screen === 'workout') {
          return '<div class="u-page"><header class="u-head">' + btn('tab', 'u-round', svg('down'), t('common.back'), 'today') + '<p><b>Full Body A</b><small>' + did(s) + '/' + all(s) + '</small></p></header><div class="u-ticks">'
            + s.lifts.map(function (x) { return bar(x.sets.filter(Boolean).length / x.sets.length); }).join('') + '</div>' + V.set(s) + V.queue(s)
            + (did(s) ? btn('finish', 'u-quiet', esc(t('ws.finishEarly %lld %lld', did(s), all(s)))) : '') + '</div>';
        }
        if (s.screen === 'rest') return '<div class="u-page u-page--rest"><header class="u-head">' + btn('back', 'u-round', svg('down'), t('koa.rest.minimize')) + '</header>' + V.rest(s) + '</div>';
        if (s.screen === 'finish') return '<div class="u-page u-page--rest">' + V.finish(s) + '</div>';
        if (s.screen === 'progress') return '<div class="u-page u-page--tabs"><h3 class="u-title">' + esc(t('tab.progress')) + '</h3>' + V.letter(s) + '<h4>' + esc(t('strength.title')) + '</h4>' + V.gains(s) + '<div class="u-card">' + V.rank(s) + '</div></div>' + V.tabs(s);
        return '<div class="u-page u-page--tabs"><p class="u-brand"><svg viewBox="-46 -40 92 80" aria-hidden="true"><path d="' + env.logo + '"/></svg>ASCND</p>' + V.rank(s) + V.plan(s) + (s.trained || s.off ? '' : V.sore(s)) + (s.off ? '' : V.day(s)) + '</div>' + V.tabs(s);
      },
    };
    return V;
  }

  // ---- Bấm gì thì đổi gì ----
  function press(s, act, arg) {
    var x = s.lifts[s.at];
    if (act === 'start' && s.trained) s.screen = 'finish';
    else if (act === 'start') { s.at = Math.max(0, next(s)); s.screen = 'workout'; }
    else if (act === 'more') s.more = !s.more;
    else if (act === 'sore') { s.sore = +arg; s.more = s.sore === 3 || s.more; }
    else if (act === 'light') { s.light = !s.light; s.lifts.forEach(function (y) { if (s.light) { if (!y.sets[1]) y.sets.length = 1; } else if (y.sets.length < 2) y.sets.push(null); }); }
    else if (act === 'off') { s.off = true; s.more = false; }
    else if (act === 'keep') s.off = false;
    else if (act === 'kg') x.kg = Math.max(20, Math.min(300, x.kg + 2.5 * arg));
    else if (act === 'reps') x.reps = Math.max(1, Math.min(30, x.reps + +arg));
    else if (act === 'pick') { if (open(s.lifts[+arg]) >= 0) s.at = +arg; }
    else if (act === 'log') {
      var k = open(x);
      if (k < 0) return;
      x.sets[k] = { kg: x.kg, reps: x.reps };
      s.just = { lift: s.at, set: x.sets[k] };
      s.left = s.total = REST; s.paused = false;
      if (next(s) < 0) finish(s); else s.screen = 'rest';
    }
    else if (act === 'less') s.left = Math.max(0, s.left - 15);
    else if (act === 'plus') { s.left += 15; s.total = Math.max(s.total, s.left); }
    else if (act === 'pause') s.paused = !s.paused;
    else if (act === 'go' || act === 'back') { s.at = Math.max(0, next(s)); s.screen = 'workout'; }
    else if (act === 'finish') finish(s);
    else if (act === 'tab') s.screen = arg;
  }
  function finish(s) {
    if (!s.trained) {
      var pr = s.lifts.some(function (x) { return best(x) > max(x.last.kg, x.last.reps) + 1e-6; });
      s.earned = 10 + (pr ? 4 : 0); s.gains += s.earned; s.trained = true;
    }
    s.screen = 'finish';
  }

  var api = { kit: kit, fresh: fresh, press: press };
  if (typeof module !== 'undefined' && module.exports) { module.exports = api; return; }

  // ---- Trên trang ----
  var box = document.querySelector('[data-demo]');
  if (!box || !box.showModal) return;
  var env = JSON.parse(document.getElementById('demo-env').textContent), V = kit(env), s = fresh();
  var app = box.querySelector('[data-app]'), cards = document.querySelectorAll('[data-card]');
  var calm = matchMedia('(prefers-reduced-motion: reduce)').matches, steps = box.querySelectorAll('[data-step]'), rail = box.querySelectorAll('[data-go]');
  var shown = null, beatAt = 0;

  // Trang cấm style viết liền (CSP), nên bề rộng thanh đặt bằng script.
  var widths = function (el) { el.querySelectorAll('[data-w]').forEach(function (x) { x.style.width = x.getAttribute('data-w') + '%'; }); };
  var fill = function (el, html) {
    var f = document.activeElement, act = el.contains(f) && f.getAttribute('data-act'), arg = act && f.getAttribute('data-arg');
    el.innerHTML = html;
    widths(el);
    if (!act) return;
    var same = [].filter.call(el.querySelectorAll('[data-act="' + act + '"]'), function (x) { return x.getAttribute('data-arg') === arg; })[0];
    if (same) same.focus({ preventScroll: true });
  };
  var chapter = { today: 0, workout: 1, rest: 2, finish: 3, progress: 3 };
  var draw = function () {
    cards.forEach(function (c) { var k = c.getAttribute('data-card'); fill(c, k === 'set' && next(s) < 0 ? V.queue(s) : V[k](s, true)); });
    if (!box.open) return;
    var y = app.firstChild ? app.firstChild.scrollTop : 0, moved = shown !== s.screen;
    fill(app, V.screen(s));
    app.classList.toggle('is-new', moved);
    if (!moved) app.firstChild.scrollTop = y;
    else {
      app.setAttribute('data-screen', s.screen);
      if (!app.contains(document.activeElement)) { app.tabIndex = -1; app.focus({ preventScroll: true }); }
      if ((s.screen === 'rest' || s.screen === 'finish') && app.querySelector('.u-pill')) party();
    }
    shown = s.screen;
    steps.forEach(function (x, k) { x.hidden = k !== chapter[s.screen]; });
    rail.forEach(function (x, k) { if (k === chapter[s.screen]) x.setAttribute('aria-current', 'step'); else x.removeAttribute('aria-current'); });
  };

  var party = function () {
    if (calm || !app.animate) return;
    var hue = ['#f2636b', '#ff9230', '#e8b33f', '#fff', '#3aa0ff'], w = app.clientWidth;
    for (var k = 0; k < 34; k++) {
      var d = document.createElement('i');
      d.className = 'u-bit'; d.style.background = hue[k % 5]; d.style.left = Math.random() * 100 + '%';
      app.appendChild(d);
      d.animate([{ transform: 'translate(0,-20px) rotate(0)', opacity: 1 }, { transform: 'translate(' + (Math.random() - 0.5) * w * 0.4 + 'px,' + app.clientHeight * (0.45 + Math.random() * 0.4) + 'px) rotate(' + Math.random() * 900 + 'deg)', opacity: 0 }],
        { duration: 1800 + Math.random() * 1400, delay: 500 + Math.random() * 300, easing: 'cubic-bezier(.2,.6,.5,1)', fill: 'both' }).onfinish = function () { this.remove(); }.bind(d);
    }
  };

  // Đồng hồ nghỉ chạy thật, theo giờ máy để không lệch khi đổi tab.
  setInterval(function () {
    var now = Date.now(), gone = Math.floor((now - beatAt) / 1000);
    if (!box.open || s.screen !== 'rest' || s.paused) { beatAt = now; return; }
    if (gone < 1) return;
    beatAt += gone * 1000;
    s.left = Math.max(0, s.left - gone);
    if (!s.left) { press(s, 'go'); draw(); return; }
    app.querySelector('[data-clock]').textContent = clock(s.left);
    app.querySelector('[data-left]').style.width = s.left / s.total * 100 + '%';
  }, 200);

  var enter = function () {
    if (box.open) return;
    shown = null; box.showModal(); document.documentElement.classList.add('is-trying');
    dispatchEvent(new CustomEvent('ascnd:demo', { detail: true }));
  };
  box.addEventListener('close', function () { document.documentElement.classList.remove('is-trying'); dispatchEvent(new CustomEvent('ascnd:demo', { detail: false })); draw(); });

  document.addEventListener('click', function (e) {
    var b = e.target.closest('[data-act],[data-try],[data-go],[data-again],[data-leave]');
    if (!b) return;
    if (b.hasAttribute('data-leave')) { box.close(); return; }
    if (b.hasAttribute('data-try')) { enter(); draw(); return; }
    if (b.hasAttribute('data-again')) { s = fresh(); draw(); return; }
    if (b.hasAttribute('data-go')) {
      var to = b.getAttribute('data-go');
      if (to === 'workout' && next(s) < 0) to = 'finish';
      if (to === 'rest') { if (next(s) < 0) to = 'finish'; else if (!s.just) { s.at = 0; s.lifts[0].kg = 82.5; press(s, 'log'); } s.left = s.total = REST; }
      if (to === 'workout') press(s, 'start');
      s.screen = to; draw(); return;
    }
    var act = b.getAttribute('data-act'), inside = box.contains(b);
    press(s, act, b.getAttribute('data-arg'));
    beatAt = Date.now();
    // Trên trang, nút chuyển màn thì mở bản dùng thử ngay màn đó; các nút còn lại đổi số tại chỗ.
    if (!inside && ['start', 'log', 'go', 'tab'].indexOf(act) >= 0) enter();
    draw();
  });
  document.documentElement.classList.add('can-try');
  draw();
})(this);
