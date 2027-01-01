// Chuyển động của trang chủ. Không có tệp này (hay khi người dùng bật Giảm chuyển động) trang vẫn đủ nội dung.
(function () {
  var root = document.documentElement;
  var moves = root.classList.contains('moves');
  var clamp = function (v, a, b) { return Math.min(b, Math.max(a, v)); };
  var ease = function (v) { v = clamp(v, 0, 1); return v * v * (3 - 2 * v); };
  var span = function (p, a, b) { return ease((p - a) / (b - a)); };

  // Chuột (−1…1) đổi hướng đèn; trên màn cảm ứng đèn tự trôi chậm.
  var aim = 0, hovered = false;
  addEventListener('pointermove', function (e) { if (e.pointerType === 'mouse') { hovered = true; aim = e.clientX / innerWidth * 2 - 1; } }, { passive: true });

  // Một chuỗi khung hình: tải thưa trước rồi lấp dần, lúc nào cũng vẽ được khung gần nhất đã có.
  function reel(dir, count) {
    var imgs = [], order = [0], step = 16, k;
    for (; step >= 1; step /= 2) for (k = 0; k < count; k += step) if (order.indexOf(k) < 0) order.push(k);
    var next = 0;
    var pull = function () {
      if (next >= order.length) return;
      var n = order[next++], img = new Image();
      img.onload = function () { img.ok = true; pull(); };
      img.onerror = pull;
      img.src = dir + ('00' + n).slice(-3) + '.webp';
      imgs[n] = img;
    };
    return {
      start: function () { if (!next) for (var q = 0; q < 6; q++) pull(); },
      at: function (n) {
        n = clamp(Math.round(n), 0, count - 1);
        for (var d = 0; d < count; d++) {
          if (imgs[n - d] && imgs[n - d].ok) return imgs[n - d];
          if (imgs[n + d] && imgs[n + d].ok) return imgs[n + d];
        }
        return null;
      },
    };
  }

  // Vẽ kín khung (như object-fit: cover), phóng quanh một điểm.
  function painter(canvas) {
    var c = canvas.getContext('2d'), w = 0, h = 0;
    return {
      fit: function () {
        var r = Math.min(devicePixelRatio || 1, 2, 1920 / canvas.clientWidth);
        var nw = Math.round(canvas.clientWidth * r), nh = Math.round(canvas.clientHeight * r);
        if (nw !== w || nh !== h) { canvas.width = w = nw; canvas.height = h = nh; }
      },
      clear: function () { c.globalCompositeOperation = 'source-over'; c.globalAlpha = 1; c.fillStyle = '#000'; c.fillRect(0, 0, w, h); },
      put: function (img, alpha, zoom, add) {
        if (!img || alpha <= 0.002) return;
        var s = Math.max(w / img.naturalWidth, h / img.naturalHeight) * zoom, iw = img.naturalWidth * s, ih = img.naturalHeight * s;
        c.globalCompositeOperation = add ? 'lighter' : 'source-over';
        c.globalAlpha = Math.min(1, alpha);
        c.drawImage(img, (w - iw) / 2, (h - ih) / 2, iw, ih);
      },
    };
  }

  // Ba lớp đèn quay riêng, cộng lại trên canvas nên từng đèn sáng tối được.
  function lamps(dir) {
    return ['left', 'right', 'top'].map(function (n) {
      var img = new Image();
      img.onload = function () { img.ok = true; };
      img.src = dir + 'pass-' + n + '.webp';
      return img;
    });
  }
  function shine(p, lights, on, now, zoom, turn) {
    var levels = [on[0] * (0.72 - turn * 0.5), on[1] * (0.72 + turn * 0.5), on[2]];
    lights.forEach(function (img, k) { if (img.ok) p.put(img, levels[k], zoom, true); });
  }

  // Ma trận đưa một hình chữ nhật w × h vào bốn góc màn hình của khung đang vẽ.
  function warp(q, w, h, size) {
    var p = q.map(function (v) { return v * size; });
    var x0 = p[0], y0 = p[1], x1 = p[2], y1 = p[3], x2 = p[4], y2 = p[5], x3 = p[6], y3 = p[7];
    var ax = x1 - x2, bx = x3 - x2, cx = x0 - x1 + x2 - x3, ay = y1 - y2, by = y3 - y2, cy = y0 - y1 + y2 - y3;
    var d = ax * by - bx * ay, g = (cx * by - bx * cy) / d, k = (ax * cy - cx * ay) / d;
    return 'matrix3d(' + [(x1 - x0 + g * x1) / w, (y1 - y0 + g * y1) / w, 0, g / w, (x3 - x0 + k * x3) / h, (y3 - y0 + k * y3) / h, 0, k / h, 0, 0, 1, 0, x0, y0, 0, 1].join(',') + ')';
  }

  // iPhone: xoay từ cạnh ra mặt trước rồi đi qua từng màn của app. `u` là số chương: âm là đang xoay ra, 0…3 là bốn màn.
  function phoneScene(el, tall) {
    var LEAD = 0.6;
    var count = +el.getAttribute('data-count'), set = reel(el.getAttribute('data-frames'), count);
    var quads = el.getAttribute('data-quad').split(',').map(function (q) { return q.split(' ').map(Number); });
    var rig = el.querySelector('.now__rig'), glass = el.querySelector('.glass'), shots = glass.querySelectorAll('img');
    var texts = el.querySelectorAll('.now__text'), tabs = el.querySelectorAll('.rail button'), rail = el.querySelector('.rail');
    var pen = painter(rig.querySelector('canvas')), cur = null, N = shots.length, asked = false;
    // bắt đầu xoay từ lúc phần này vừa ló lên
    var reach = function (r) { return r.height - innerHeight * 0.45; };
    tabs.forEach(function (b, k) {
      b.addEventListener('click', function () {
        var r = el.getBoundingClientRect();
        go(scrollY + r.top - innerHeight * 0.55 + (k + 0.45 + LEAD) / (N + LEAD) * reach(r));
      });
    });
    return function (dt, turn) {
      var r = el.getBoundingClientRect();
      if (r.top > innerHeight * 2 || r.bottom < 0) return;
      set.start();
      if (!asked) { asked = true; shots.forEach(function (x) { x.loading = 'eager'; }); }
      if (r.top > innerHeight) return;
      var want = clamp((innerHeight * 0.55 - r.top) / reach(r), 0, 1);
      if (cur === null) cur = want;
      cur += (want - cur) * (1 - Math.exp(-dt * pace));
      var u = cur * (N + LEAD) - LEAD;
      // khung 38 là thẳng mặt; qua mỗi chương máy nghiêng nhẹ sang khung cuối rồi về
      var sway = 0.5 - 0.5 * Math.cos(Math.PI * Math.max(0, u));
      var n = Math.round(38 * ease((u + LEAD) / (LEAD + 0.1)) + (count - 1 - 38) * sway), img = set.at(n), size = rig.offsetWidth;
      pen.fit(); pen.clear(); pen.put(img, 1, 1, false);
      var got = img ? +img.src.slice(-8, -5) : n; // khung gần nhất đã tải: góc màn hình phải theo đúng khung đó
      glass.style.transform = warp(quads[got], 400, 869.65, size);
      glass.style.opacity = span(u, -0.42, -0.2) * (got > 6 ? 1 : 0);
      shots.forEach(function (x, k) {
        // Màn nghỉ hiện ngay tại chỗ sau cú chạm "Xong set"; các màn khác trượt lên.
        var a = k ? span(u, k - 0.13, k + 0.07) : 1, b = k + 1 < N ? span(u, k + 0.87, k + 1.07) : 0, fade = k === 2;
        x.style.visibility = a > 0 && b < 1 ? 'visible' : 'hidden';
        x.style.opacity = fade ? a : 1 - (k === 1 ? 0 : 0.55 * b);
        x.style.transform = 'translateY(' + (fade ? -28 * b : (1 - a) * 100 - (k === 1 ? 0 : 28 * b)) + '%)';
      });
      var side = tall.matches ? 0 : 1, tap = Math.exp(-Math.pow((u - 1.86) / 0.05, 2));
      rig.style.transform = 'translate(-50%,-50%) translateX(' + (span(u, -0.35, 0.05) * 20 * side + turn * 0.6) + 'vw) scale(' + (1 - 0.025 * tap) + ')';
      texts.forEach(function (x, k) {
        var a = span(u, k - 0.02, k + 0.14), z = k + 1 < N ? span(u, k + 0.8, k + 0.92) : 0;
        x.style.opacity = a * (1 - z);
        x.style.visibility = a > 0 && z < 1 ? 'visible' : 'hidden';
        x.style.transform = 'translateY(' + ((1 - a) * 2.5 - z * 2) + 'rem)';
      });
      rail.style.opacity = span(u, -0.2, 0.05);
      tabs.forEach(function (x, k) {
        var on = clamp(Math.floor(u + 0.05), 0, N - 1) === k;
        x.firstChild.style.transform = 'scaleX(' + clamp(u + 0.05 - k, 0, 1) + ')';
        if (on) x.setAttribute('aria-current', 'step'); else x.removeAttribute('aria-current');
      });
    };
  }

  // Máy đứng yên (phần ngôn ngữ): ghép ảnh màn hình vào khung máy đã quay.
  var stills = document.querySelectorAll('[data-warp]');
  var seat = function () {
    stills.forEach(function (a) {
      a.querySelector('.glass').style.transform = warp(a.getAttribute('data-warp').split(' ').map(Number), 400, 869.65, a.querySelector('.phone__rig').offsetWidth);
      a.classList.add('is-seated');
    });
  };
  if (stills.length) { seat(); addEventListener('resize', seat); }

  // Cuộn chuột mượt bằng Lenis (MIT). Màn cảm ứng và Giảm chuyển động thì cuộn như thường.
  var glide = moves && window.Lenis && matchMedia('(hover: hover) and (pointer: fine)').matches ? new window.Lenis({ autoRaf: true, lerp: 0.13, anchors: true }) : null;
  var pace = glide ? 20 : 9; // đã có Lenis làm mượt thì cảnh bám sát hơn, không trễ hai lần
  var go = function (y) { if (glide) glide.scrollTo(y); else scrollTo({ top: y, behavior: moves ? 'smooth' : 'auto' }); };

  var film = document.querySelector('[data-film]');
  if (film && moves) {
    var frames = film.getAttribute('data-frames');
    var tall = matchMedia('(max-aspect-ratio: 9/10)');
    var kind, real, lights;
    var load = function () {
      kind = tall.matches ? 'tall' : 'wide';
      real = reel(frames + kind + '/', +film.getAttribute('data-' + kind));
      lights = lamps(frames + kind + '/');
      real.start();
    };
    load();
    tall.addEventListener('change', load);

    var pen = painter(film.querySelector('canvas'));
    var hero = film.querySelector('.hero');
    var beats = film.querySelectorAll('[data-beat]');
    var end = document.querySelector('[data-end]');
    var endPen = painter(end.querySelector('canvas'));
    var phone = phoneScene(document.querySelector('[data-phone]'), tall);


    var born = 0, last = 0, cur = null, turn = 0;
    var seen = function (r) { return r.bottom > 0 && r.top < innerHeight; };
    // Đèn trái, đèn phải rồi đèn trần. Mỗi đèn chớp một nhịp trước khi đứng, như đèn thật.
    var strike = function (t) { return t < 0 ? 0 : t < 0.07 ? 0.7 : t < 0.15 ? 0.1 : 0.25 + 0.75 * ease((t - 0.15) / 0.9); };

    var draw = function (now) {
      requestAnimationFrame(draw);
      var dt = Math.min(0.05, (now - last) / 1000 || 0.016);
      last = now;
      turn += ((hovered ? aim : Math.sin(now / 2600) * 0.7) - turn) * (1 - Math.exp(-dt * 4));

      var r = film.getBoundingClientRect();
      var want = clamp(-r.top / (r.height - innerHeight), 0, 1);
      if (cur === null) cur = want;
      cur += (want - cur) * (1 - Math.exp(-dt * pace)); // cuộn giật vẫn ra chuyển động liền
      if (Math.abs(want - cur) < 0.0002) cur = want;

      if (seen(r)) {
        if (!born && lights.every(function (x) { return x.ok; })) born = now;
        var age = born ? (now - born) / 1000 : 0;
        if (cur > 0.02) age = Math.max(age, 3);
        pen.fit(); pen.clear();
        var intro = 1 + 0.1 * Math.pow(1 - clamp(age / 2.6, 0, 1), 3);
        var into = span(cur, 0.004, 0.05);
        if (into < 1) shine(pen, lights, [strike(age - 0.05), strike(age - 0.35), ease((age - 0.55) / 1.2)], now, intro, turn);
        // 0…0,86 là trọn một rep; phần còn lại lao vào tâm bánh tạ.
        var gate = clamp((cur - 0.86) / 0.13, 0, 1);
        if (into > 0) pen.put(real.at(clamp(cur / 0.86, 0, 1) * (+film.getAttribute('data-' + kind) - 1)), into * (1 - span(gate, 0.72, 1)), 1 + 6 * gate * gate * gate, false);

        var out = span(cur, 0.015, 0.1);
        hero.style.opacity = 1 - out;
        hero.style.transform = 'translateY(' + (-out * 3) + 'rem)';
        hero.style.visibility = out === 1 ? 'hidden' : '';
        [[0.29, 0.36, 0.47, 0.53], [0.56, 0.63, 0.73, 0.79]].forEach(function (b, k) {
          var a = span(cur, b[0], b[1]), z = span(cur, b[2], b[3]);
          beats[k].style.opacity = a * (1 - z);
          beats[k].style.transform = 'translateY(' + ((1 - a) * 3.5 - z * 2.5) + 'rem)';
        });
      }

      phone(dt, turn);

      var e = end.getBoundingClientRect();
      if (seen(e)) {
        var v = clamp((innerHeight - e.top) / innerHeight, 0, 1);
        endPen.fit(); endPen.clear();
        shine(endPen, lights, [span(v, 0.35, 0.8), span(v, 0.5, 0.9), span(v, 0.6, 1)], now, 1.06 - 0.06 * v, turn);
        if (v > 0.55) end.classList.add('is-lit');
      }
    };
    requestAnimationFrame(draw);
    setTimeout(function () { film.classList.add('is-lit'); }, 700);
  }

  // Kéo để xoay bài tập. Chưa ai chạm thì tự xoay chậm khi đang trên màn hình.
  var spin = document.querySelector('[data-turn]');
  if (spin && 'IntersectionObserver' in window) {
    var total = +spin.getAttribute('data-count');
    var set = reel(spin.getAttribute('data-frames'), total);
    var brush = painter(spin.querySelector('canvas'));
    var pos = 6, speed = 0, held = false, touched = false, shown = false, before = 0, x0 = 0, drawn = -1;
    var paint = function (now) {
      if (!shown) return;
      requestAnimationFrame(paint);
      var dt = Math.min(0.05, (now - before) / 1000 || 0.016);
      before = now;
      if (!held) {
        speed += ((touched || !moves ? 0 : 5.5) - speed) * (1 - Math.exp(-dt * 2.4));
        pos += speed * dt;
      }
      pos = ((pos % total) + total) % total;
      var n = Math.round(pos) % total, img = set.at(n);
      if (!img || (img === drawn && !held)) return;
      spin.classList.add('is-live'); // canvas phải hiện rồi mới đo được cỡ
      brush.fit(); brush.clear(); brush.put(img, 1, 1, false);
      drawn = img;
      spin.setAttribute('aria-valuenow', Math.round(n / total * 360));
    };
    new IntersectionObserver(function (es) {
      var was = shown;
      shown = es[0].isIntersecting;
      if (shown && !was) { set.start(); before = 0; requestAnimationFrame(paint); }
    }, { rootMargin: '60% 0px' }).observe(spin);

    spin.tabIndex = 0;
    spin.setAttribute('role', 'slider');
    spin.setAttribute('aria-label', spin.querySelector('img').alt + '. ' + spin.getAttribute('data-label'));
    spin.setAttribute('aria-valuemin', '0');
    spin.setAttribute('aria-valuemax', '360');
    spin.setAttribute('aria-valuenow', '45');
    var touch = function () { touched = true; spin.classList.add('is-touched'); };
    var stamp = 0;
    spin.addEventListener('pointerdown', function (e) { held = true; speed = 0; x0 = e.clientX; stamp = e.timeStamp; spin.setPointerCapture(e.pointerId); });
    spin.addEventListener('pointermove', function (e) {
      if (!held) return;
      var d = (e.clientX - x0) / spin.clientWidth * total;
      if (Math.abs(d) > 0.2) touch();
      pos -= d; speed = clamp(-d / Math.max(0.008, (e.timeStamp - stamp) / 1000), -60, 60);
      x0 = e.clientX; stamp = e.timeStamp;
    });
    ['pointerup', 'pointercancel', 'lostpointercapture'].forEach(function (n) { spin.addEventListener(n, function () { held = false; }); });
    spin.addEventListener('dragstart', function (e) { e.preventDefault(); });
    spin.addEventListener('keydown', function (e) {
      var way = { ArrowRight: 1, ArrowUp: 1, ArrowLeft: -1, ArrowDown: -1 }[e.key];
      if (way) { e.preventDefault(); touch(); speed = 0; pos += way * 2; }
    });
  }

  // Koa gánh tạ: cùng nhịp với KoaLift của app (3,4 giây một lần). Mỗi khung là một mức hạ người.
  var mate = document.querySelector('[data-koa]');
  if (mate && moves && 'IntersectionObserver' in window) {
    var most = +mate.getAttribute('data-count'), poses = reel(mate.getAttribute('data-frames'), most);
    var ink = mate.querySelector('canvas').getContext('2d'), there = false, from = 0, was = null;
    var lift = function (now) {
      if (!there) return;
      requestAnimationFrame(lift);
      from = from || now + 500;
      var p = Math.max(0, now - from) / 1000 % 3.4;
      var img = poses.at((ease(p / 1.15) - ease((p - 1.4) / 1)) * (most - 1));
      if (!img || img === was) return;
      ink.clearRect(0, 0, 1200, 960);
      ink.drawImage(img, 0, 0);
      was = img;
      mate.classList.add('is-live');
    };
    new IntersectionObserver(function (es) {
      var on = es[0].isIntersecting;
      if (on && !there) { poses.start(); requestAnimationFrame(lift); }
      there = on;
    }, { rootMargin: '30% 0px' }).observe(mate);
  }

  // Mục lục trang pháp lý: sáng mục đang đọc.
  var links = document.querySelectorAll('.toc-side a');
  if (links.length && 'IntersectionObserver' in window) {
    var io = new IntersectionObserver(function (es) {
      es.forEach(function (e) {
        if (!e.isIntersecting) return;
        links.forEach(function (a) { a.classList.toggle('is-here', a.hash === '#' + e.target.id); });
      });
    }, { rootMargin: '-15% 0px -75% 0px' });
    document.querySelectorAll('.legal .block').forEach(function (b) { io.observe(b); });
  }
})();
