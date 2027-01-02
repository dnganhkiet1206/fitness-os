// The try-it demo on the landing page: ASCND's own training screens, drawn in HTML and driven by one small state.
// Nothing is stored or sent. `build.mjs` runs the same views in Node, so the page shows the cards without JavaScript too.
// Every string comes from the app's Localizable.xcstrings: build.mjs collects the keys passed to t() below.
//
// Bản dùng thử trên trang chủ: các màn của app vẽ bằng HTML, chung một trạng thái. App trong máy nói tiếng Anh ở cả ba trang (Kiệt 01/01/2027). Không lưu, không gửi gì.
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
      meals: [{ food: 0, slot: 0 }], water: 1000, bed: 1380, wake: 420, wakings: 0, rested: 3, slept: false, weight: 76, weighed: false,
    };
  };

  // Món ví dụ: tên, kcal, đạm, tinh bột, béo, chất xơ. Mục tiêu một ngày ở GOALS, cùng thứ tự.
  var FOODS = [['Oatmeal', 380, 14, 62, 9, 8], ['Chicken & rice', 650, 48, 78, 14, 4], ['Salmon salad', 720, 42, 38, 42, 9], ['Greek yogurt', 180, 18, 12, 6, 0], ['Banana', 105, 1, 27, 0, 3], ['Protein shake', 160, 30, 6, 2, 1]];
  var GOALS = [2600, 150, 320, 80, 30], DRINK = 2500, ML = 250, SLEEP = 480;
  var eaten = function (s) { return GOALS.map(function (_, k) { return s.meals.reduce(function (n, m) { return n + FOODS[m.food][k + 1]; }, 0); }); };
  var asleep = function (s) { return (s.wake - s.bed + 1440) % 1440; };
  // Cùng cách chấm với SleepSurvey của app: từ 10 trừ dần, dưới 6 giờ trừ thêm 1.
  var score = function (s) { return Math.max(1, 10 - [0, 1, 3][s.wakings] - [4, 3, 1, 0][s.rested] - (asleep(s) < 360 ? 1 : 0)); };
  var hours = function (m) { return Math.floor(m / 60) + 'h' + ('0' + m % 60).slice(-2); };
  var hour = function (m) { return (Math.floor(m / 60) % 12 || 12) + ':' + ('0' + m % 60).slice(-2) + (m < 720 ? ' AM' : ' PM'); };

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
    heart: '<path d="M12 20S3.5 15 3.5 9.200A4.700 4.700 0 0 1 12 6.500a4.700 4.700 0 0 1 8.500 2.700C20.500 15 12 20 12 20z"/><path d="m12.800 8.500-3 4h4.400l-3 4" stroke-width="1.700"/>',
    fork: '<path d="M7 4v5.500M4.500 4v3.500a2.500 2.500 0 0 0 5 0V4M7 10v10M17 20V4c-2.500 1-3.500 4-3.500 8H17"/>', drop: '<path d="M12 3.500s6.200 6.600 6.200 11a6.200 6.200 0 0 1-12.400 0c0-4.400 6.200-11 6.200-11z"/>',
    moon: '<path d="M19.500 14.500A8 8 0 0 1 9.500 4.500a8 8 0 1 0 10 10z"/>', sun: '<circle cx="12" cy="12" r="4"/><path d="M12 3v2M12 19v2M3 12h2M19 12h2M5.600 5.600 7 7M17 17l1.400 1.400M18.400 5.600 17 7M7 17l-1.400 1.400"/>',
    scale: '<rect x="4" y="4" width="16" height="16" rx="4.500"/><path d="M8 10a5.500 5.500 0 0 1 8 0M12 12.500l1.500-3"/>', cross: '<path d="m7 7 10 10M17 7 7 17"/>',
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

      // "Your day": bốn việc của ngày, tranh của app; giấc ngủ dùng nền đêm, không dùng Koa nhắm mắt (Kiệt 01/01/2027).
      day: function (s) {
        var e = eaten(s), small = function (to, art, name, value) { return btn('tab', 'u-card u-day u-day--half', art + '<span><small>' + esc(name) + '</small><b>' + value + '</b></span>', '', to); };
        return '<h4>' + esc(t('day.card.title')) + '</h4>' + btn('start', 'u-card u-day', img('day-workout', 'u-day__art', 638, 384) + '<span><small>' + esc(t('ps.g.training')) + '</small><b>Full Body A</b><small>' + did(s) + '/' + all(s) + ' ' + esc(t('koa.reaction.sets')) + '</small></span>')
          + '<div class="u-pair">' + small('food', img('day-meal', 'u-day__art', 480, 289), t('tab.nutrition'), n(e[0]) + ' kcal') + small('water', img('day-water', 'u-day__art', 480, 289), t('water.card.title'), n(s.water / 1000) + ' / 2.5 L') + '</div>'
          + btn('tab', 'u-card u-night u-day', svg('moon') + '<span><small>' + esc(t('ps.g.sleep')) + '</small><b>' + hours(asleep(s)) + '</b></span><em>' + esc(s.slept ? t('day.tile.logged') : t('day.tile.todo')) + '</em>', '', 'sleep');
      },

      // Trang Performance: hai nửa Tập luyện / Dinh dưỡng.
      halves: function (s) {
        return '<div class="u-halves">' + [['train', 'bar', t('tab.workouts')], ['food', 'fork', t('tab.nutrition')]].map(function (x) {
          return btn('tab', 'u-half u-half--' + x[0] + (s.screen === x[0] ? ' is-on' : ''), '<i>' + svg(x[1]) + '</i>' + esc(x[2]), '', x[0]);
        }).join('') + '</div>';
      },

      train: function (s) {
        var mark = ['tick', '', 'tick', '', s.trained ? 'tick' : 'now', '', 'plan'];
        return '<p class="u-between"><b>' + esc(t('workoutshome.week')) + '</b><small>' + esc(t('workoutshome.week.count %lld %lld', s.trained ? 3 : 2, 4)) + '</small></p>'
          + '<ol class="u-week">' + ['Mo', 'Tu', 'We', 'Th', 'Fr', 'Sa', 'Su'].map(function (d, k) {
            return '<li class="' + (k === 4 ? 'is-today' : '') + '"><small>' + d + '</small><b>' + [28, 29, 30, 31, 1, 2, 3][k] + '</b><i class="' + mark[k] + '">' + (mark[k] === 'tick' ? svg('tick') : '') + '</i></li>';
          }).join('') + '</ol>'
          + '<div class="u-card u-hero"><p class="u-eyebrow">' + esc(t('tab.today')) + '</p><h3>Full Body A</h3><p class="u-dim">' + esc(t('today.minutes %lld', s.light ? 8 : 15)) + '</p>' + img('bench', 'u-hero__art', 760, 594)
          + (s.trained ? btn('tab', 'u-main', esc(t('tab.progress')), '', 'progress') : btn('start', 'u-main', esc(t('today.start')))) + '</div>'
          + '<div class="u-card u-list">' + s.lifts.map(function (x, k) { return '<div class="u-row"><i>' + (k + 1) + '</i><span>' + x.name + '<small>' + x.sets.length + ' × ' + x.last.reps + ' · ' + esc(muscle(x)) + '</small></span><b>' + n(x.last.kg) + ' kg</b></div>'; }).join('') + '</div>';
      },

      food: function (s) {
        var e = eaten(s), left = GOALS[0] - e[0], C = 2 * Math.PI * 52, share = Math.min(1, e[0] / GOALS[0]);
        var slots = [t('diary.meal.breakfast'), t('diary.meal.lunch'), t('diary.meal.dinner'), t('diary.meal.snack')];
        var names = [t('ep.protein'), t('ep.carbs'), t('ep.fat'), t('ep.fiber')];
        return '<div class="u-card u-kcal"><div class="u-ring"><svg viewBox="0 0 120 120" aria-hidden="true"><circle cx="60" cy="60" r="52"/><circle cx="60" cy="60" r="52" stroke-dasharray="' + (C * share).toFixed(1) + ' ' + C.toFixed(1) + '"/></svg><p><b>' + n(Math.abs(left)) + '</b><small>' + esc(left >= 0 ? t('nc.ring.left') : t('nc.ring.over')) + '</small></p></div><dl>'
          + names.map(function (x, k) { return '<div><dt>' + esc(x) + '</dt><dd>' + e[k + 1] + ' <small>/ ' + GOALS[k + 1] + ' g</small></dd>' + bar(e[k + 1] / GOALS[k + 1]) + '</div>'; }).join('') + '</dl></div>'
          + '<h4>' + esc(t('nc.log.prompt')) + '</h4><div class="u-foods">' + FOODS.map(function (x, k) { return btn('eat', 'u-food', svg('plus') + '<span>' + esc(x[0]) + '<small>' + x[1] + ' kcal</small></span>', '', k); }).join('') + '</div>'
          + '<p class="u-between"><b>' + esc(t('nc.meals')) + '</b>' + (s.meals.some(function (m) { return m.again; }) ? '' : btn('again', 'u-tag', esc(t('meal.yesterday.title')))) + '</p>'
          + (s.meals.length ? '<div class="u-card u-list u-meals">' + s.meals.map(function (m, k) { var f = FOODS[m.food]; return '<div class="u-row"><i>' + svg('fork') + '</i><span>' + esc(f[0]) + '<small>' + esc(slots[m.slot]) + '</small></span><b>' + f[1] + ' kcal ' + btn('uneat', 'u-x', svg('cross'), t('nc.slot.undo.a11y %@', f[0]), k) + '</b></div>'; }).join('') + '</div>' : '<p class="u-dim">' + esc(t('nc.slot.empty')) + '</p>')
          + V.water(s);
      },

      water: function (s) {
        return '<div class="u-card u-water"><p class="u-between"><b>' + esc(t('water.card.title')) + '</b><small>' + esc(t('water.ofTarget %@', '2.5 L')) + '</small></p><p class="u-big">' + n(s.water / 1000) + ' <small>L</small></p>' + bar(s.water / DRINK)
          + '<div class="u-two">' + btn('sip', 'u-step', svg('minus'), t('water.a11y.undo'), -1) + btn('sip', 'u-step u-step--on', '+ ' + ML + ' ml', '', 1) + '</div></div>';
      },

      sleep: function (s) {
        var p = score(s), C = 2 * Math.PI * 16, ask = function (act, title, names, on) {
          return '<p><b>' + esc(title) + '</b></p><div class="u-four u-four--' + names.length + '">' + names.map(function (x, k) { return btn(act, 'u-chip' + (on === k ? ' is-on' : ''), esc(x), '', k); }).join('') + '</div>';
        };
        var time = function (act, icon, name, value) { return '<div class="u-time"><p>' + svg(icon) + esc(name) + '</p><output>' + hour(value) + '</output><div>' + btn(act, 'u-step', svg('minus'), name + ' − 15 min', -1) + btn(act, 'u-step', svg('plus'), name + ' + 15 min', 1) + '</div></div>'; };
        return '<div class="u-card u-dusk"><div><p class="u-eyebrow">' + esc(t('sleepv2.lastNight')) + '</p><strong>' + hours(asleep(s)) + '</strong></div><p class="u-score"><svg viewBox="0 0 40 40" aria-hidden="true"><circle cx="20" cy="20" r="16"/><circle cx="20" cy="20" r="16" stroke-dasharray="' + (C * p / 10).toFixed(1) + ' ' + C.toFixed(1) + '"/><text x="20" y="25">' + p + '</text></svg><span><b>'
          + esc(p < 5 ? t('sleepv2.band.poor') : p < 7 ? t('sleepv2.band.fair') : p < 9 ? t('sleepv2.band.good') : t('sleepv2.band.great')) + '</b><small>' + esc(t('sleepv2.score.of')) + '</small></span></p></div>'
          + '<div class="u-card u-times">' + time('bed', 'moon', t('sleepLog.bedtime'), s.bed) + time('wake', 'sun', t('sleepLog.wake'), s.wake) + '</div>'
          + '<div class="u-card u-ask">' + ask('woke', t('sleepv2.q.wakings'), [t('sleepv2.wakings.0'), t('sleepv2.wakings.1'), t('sleepv2.wakings.2')], s.wakings) + ask('rested', t('sleepv2.q.rested'), [t('sleepv2.rested.0'), t('sleepv2.rested.1'), t('sleepv2.rested.2'), t('sleepv2.rested.3')], s.rested) + '</div>'
          + btn('night', 'u-main', esc(t('sleepLog.save')));
      },

      // Bảy ngày qua: mỗi nhóm một dòng, chạm để mở.
      week: function (s) {
        var e = eaten(s), sessions = s.trained ? 3 : 2, row = function (to, tone, icon, name, value, note, ok) {
          return btn('tab', 'u-row u-row--' + tone, '<i>' + svg(icon) + '</i><span>' + esc(name) + '<small class="' + (ok ? 'is-good' : '') + '">' + esc(note) + '</small></span><b>' + value + '</b>', '', to);
        };
        var near = Math.max(0, GOALS[1] - e[1]), short = Math.max(0, SLEEP - asleep(s));
        return '<div class="u-card u-list u-seven">' + row('train', 'coral', 'bar', t('ps.g.training'), sessions + ' / 4', sessions > 2 ? t('ps.l.good') : t('ps.gap.training %lld', 1), sessions > 2)
          + row('food', 'orange', 'fork', t('ps.g.nutrition'), e[1] + ' / 150 g', near ? t('ps.near.protein %@', near) : t('ps.l.good'), !near)
          + row('sleep', 'violet', 'moon', t('ps.g.sleep'), hours(asleep(s)) + ' / 8h', short ? t('ps.near.sleep %@', short + ' min') : t('ps.l.good'), !short) + '</div>';
      },

      body: function (s) {
        var d = Math.round((s.weight - 76) * 10) / 10;
        return '<div class="u-card u-weigh"><p class="u-between"><b>' + esc(t('weight.title')) + '</b><small>' + esc(d ? t('weight.delta.vsLast %@ %@', (d > 0 ? '+' : '−') + n(Math.abs(d)), 'kg') : t('weight.delta.same')) + '</small></p><p class="u-big">' + n(s.weight) + ' <small>kg</small></p><div class="u-two u-two--three">'
          + btn('weigh', 'u-step', svg('minus'), '− 0.1 kg', -1) + btn('weigh', 'u-step', svg('plus'), '+ 0.1 kg', 1) + btn('weighed', 'u-step u-step--on', s.weighed ? svg('tick') : esc(t('common.save')), t('common.save')) + '</div></div>';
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

      rest: function (s) {
        var j = s.just, x = s.lifts[j.lift], r = beat(x, j.set), k = next(s);
        if (k < 0) k = 0;
        var y = s.lifts[k], at = Math.max(0, open(y)), left = s.left;
        return '<div class="u-rest"><p class="u-rest__what">' + x.name + ' · ' + load(j.set) + '</p>' + (r.pr ? '<p class="u-pill">' + esc(r.line) + '</p>' : '')
          + '<dl class="u-three"><div><dt>' + esc(t('koa.rest.card.load')) + '</dt><dd>' + n(j.set.kg) + ' kg</dd></div><div><dt>' + esc(t('koa.rest.card.reps')) + '</dt><dd>' + j.set.reps + '</dd></div><div class="' + (r.pr ? 'is-up' : '') + '"><dt>' + esc(t('koa.rest.card.vsLast')) + '</dt><dd>' + esc(r.delta) + '</dd></div></dl>'
          + '<div class="u-koa">' + img(r.pr ? 'koa-rest-record' : 'koa-rest-calm', 'u-koa__after', 720, 900) + '</div>'
          + '<div class="u-clock">' + btn('less', 'u-step', '−15s') + '<div><output data-clock>' + clock(left) + '</output><span class="u-bar u-bar--coral"><i data-left data-w="' + left / s.total * 100 + '"></i></span></div>' + btn('plus', 'u-step', '+15s')
          + btn('pause', 'u-step', svg(s.paused ? 'play' : 'pause'), s.paused ? t('workout.rest.resume') : t('workout.rest.pause'))
          + btn('go', 'u-next', '<b>' + esc(t('koa.rest.startNext')) + '</b><small>' + y.name + ' · ' + esc(t('ws.edit.setNumber %lld', at + 1)) + '/' + y.sets.length + ' · ' + load(y) + '</small>') + '</div></div>';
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
          ['M357 267V371H270L313 297Q327 267 357 267Z', 267, 371, Math.min(1, eaten(s)[1] / GOALS[1]), '#ff9230'], ['M362 267V371H449L405 297Q392 267 362 267Z', 267, 371, Math.min(1, asleep(s) / SLEEP), '#b96bff'],
          ['M266 377H348L292 472H212Z', 377, 472, 0.7, '#00c98a'], ['M371 377H453L507 472H427Z', 377, 472, 0, '#8a8a8e'],
          ['M209 477H289L252 540Q225 586 160 587 146 586 152 573Z', 477, 587, (s.trained ? 3 : 2) / 4, '#f2636b'], ['M430 477H510L567 573Q573 586 559 587 494 586 467 540Z', 477, 587, 1, '#7f9cc8'],
        ];
        return '<svg class="u-letter" viewBox="140 258 440 338" aria-hidden="true"><defs>' + parts.map(function (p, k) { return '<clipPath id="u-a' + k + '"><path d="' + p[0] + '"/></clipPath>'; }).join('') + '</defs>'
          + parts.map(function (p, k) { var h = (p[2] - p[1]) * p[3]; return '<path d="' + p[0] + '" fill="' + p[4] + '" opacity=".25"/><rect clip-path="url(#u-a' + k + ')" x="140" width="440" y="' + (p[2] - h) + '" height="' + h + '" fill="' + p[4] + '"/>'; }).join('') + '</svg>';
      },

      tabs: function (s) {
        return '<nav class="u-tabs">' + [['today', 'home', t('tab.today')], ['train', 'heart', t('tab.performance')], ['progress', 'trend', t('tab.progress')]].map(function (x) {
          return '<button type="button" data-act="tab" data-arg="' + x[0] + '" aria-label="' + esc(x[2]) + '"' + (s.screen === x[0] || x[0] === 'train' && s.screen === 'food' ? ' aria-current="page"' : '') + '>' + svg(x[1]) + '</button>';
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
        var title = function (x) { return '<h3 class="u-title">' + esc(x) + '</h3>'; };
        if (s.screen === 'train') return '<div class="u-page u-page--tabs">' + title(t('tab.workouts')) + V.halves(s) + V.train(s) + '</div>' + V.tabs(s);
        if (s.screen === 'food') return '<div class="u-page u-page--tabs">' + title(t('tab.nutrition')) + V.halves(s) + V.food(s) + '</div>' + V.tabs(s);
        if (s.screen === 'sleep') return '<div class="u-page"><header class="u-head">' + btn('tab', 'u-round', svg('down'), t('common.back'), 'today') + '<p><b>' + esc(t('ps.g.sleep')) + '</b></p></header>' + V.sleep(s) + '</div>';
        if (s.screen === 'progress') return '<div class="u-page u-page--tabs"><h3 class="u-title">' + esc(t('tab.progress')) + '</h3>' + V.letter(s) + '<h4>' + esc(t('ps.week')) + '</h4>' + V.week(s) + '<h4>' + esc(t('strength.title')) + '</h4>' + V.gains(s) + V.body(s) + '<div class="u-card">' + V.rank(s) + '</div></div>' + V.tabs(s);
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
    else if (act === 'eat') s.meals.push({ food: +arg, slot: +arg === 1 ? 1 : +arg === 2 ? 2 : +arg === 0 ? 0 : 3 });
    else if (act === 'uneat') s.meals.splice(+arg, 1);
    else if (act === 'again') s.meals.push({ food: 1, slot: 1, again: true }, { food: 2, slot: 2, again: true });
    else if (act === 'sip') s.water = Math.max(0, Math.min(5000, s.water + ML * arg));
    else if (act === 'bed') s.bed = (s.bed + 15 * arg + 1440) % 1440;
    else if (act === 'wake') s.wake = (s.wake + 15 * arg + 1440) % 1440;
    else if (act === 'woke') s.wakings = +arg;
    else if (act === 'rested') s.rested = +arg;
    else if (act === 'night') { s.slept = true; s.screen = 'today'; }
    else if (act === 'weigh') { s.weight = Math.max(30, Math.min(250, Math.round(s.weight * 10 + +arg) / 10)); s.weighed = false; }
    else if (act === 'weighed') s.weighed = true;
    else if (act === 'tab') { s.screen = arg === 'water' ? 'food' : arg; s.spot = arg === 'water' ? '.u-water' : ''; }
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
  if (!box) return;
  var env = JSON.parse(document.getElementById('demo-env').textContent), V = kit(env), s = fresh();
  var app = box.querySelector('[data-app]');
  var calm = matchMedia('(prefers-reduced-motion: reduce)').matches, steps = box.querySelectorAll('[data-step]'), rail = box.querySelectorAll('[data-go]');
  var shown = 'today', beatAt = 0;

  // Trang cấm style viết liền (CSP), nên bề rộng thanh đặt bằng script.
  var widths = function (el) { el.querySelectorAll('[data-w]').forEach(function (x) { x.style.width = x.getAttribute('data-w') + '%'; }); };
  var fill = function (el, html) {
    var f = document.activeElement, act = el.contains(f) && f.getAttribute('data-act'), arg = act && f.getAttribute('data-arg');
    el.innerHTML = html;
    widths(el);
    if (!act) return;
    var same = [].filter.call(el.querySelectorAll('[data-act="' + act + '"]'), function (x) { return x.getAttribute('data-arg') === arg; })[0];
    if (same) same.focus({ preventScroll: true }); else el.focus({ preventScroll: true });
  };
  var chapter = { today: 0, train: 0, workout: 1, rest: 2, food: 3, sleep: 4, finish: 5, progress: 5 };
  var draw = function () {
    var y = app.firstElementChild.scrollTop, moved = shown !== s.screen;
    fill(app, V.screen(s));
    app.classList.toggle('is-new', moved);
    if (!moved) app.firstElementChild.scrollTop = y;
    else {
      app.setAttribute('data-screen', s.screen);
      if ((s.screen === 'rest' || s.screen === 'finish') && app.querySelector('.u-pill')) party();
    }
    if (s.spot) { var spot = app.querySelector(s.spot); app.firstElementChild.scrollTop = spot.offsetTop - app.clientHeight / 3; s.spot = ''; }
    shown = s.screen;
    steps.forEach(function (x, k) { x.classList.toggle('is-on', k === chapter[s.screen]); });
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
    if (s.screen !== 'rest' || s.paused) { beatAt = now; return; }
    if (gone < 1) return;
    beatAt += gone * 1000;
    s.left = Math.max(0, s.left - gone);
    if (!s.left) { press(s, 'go'); draw(); return; }
    app.querySelector('[data-clock]').textContent = clock(s.left);
    app.querySelector('[data-left]').style.width = s.left / s.total * 100 + '%';
  }, 200);

  document.addEventListener('click', function (e) {
    var b = e.target.closest('[data-act],[data-go],[data-again]');
    if (!b) return;
    if (b.hasAttribute('data-again')) { s = fresh(); dispatchEvent(new Event('ascnd:chapter')); draw(); return; }
    if (b.hasAttribute('data-go')) {
      var to = b.getAttribute('data-go');
      if (to === 'workout' && next(s) < 0) to = 'finish';
      if (to === 'rest') { if (next(s) < 0) to = 'finish'; else if (!s.just) { s.at = 0; s.lifts[0].kg = 82.5; press(s, 'log'); } s.left = s.total = REST; }
      if (to === 'workout') press(s, 'start');
      if (to === 'finish') press(s, 'finish');
      if (to !== s.screen || to !== shown) dispatchEvent(new Event('ascnd:chapter'));
      s.screen = to; draw(); return;
    }
    press(s, b.getAttribute('data-act'), b.getAttribute('data-arg'));
    beatAt = Date.now();
    draw();
  });
  app.tabIndex = -1;
  app.inert = false;
  widths(app);
})(this);
