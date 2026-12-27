// Chuyển động của trang chủ. Không có tệp này (hay khi người dùng bật Giảm chuyển động) trang vẫn đủ nội dung.
(function () {
  var root = document.documentElement;
  var calm = matchMedia('(prefers-reduced-motion: reduce)');
  root.classList.add('js');
  if (!calm.matches) root.classList.add('moves');

  // 1. Đêm sang ngày: --p chạy 0 → 1 theo quãng cuộn của phần mở đầu.
  var dawn = document.querySelector('[data-dawn]');
  var top = document.querySelector('.top');
  if (dawn && !calm.matches) {
    var queued = false;
    var draw = function () {
      queued = false;
      var run = dawn.offsetHeight - innerHeight;
      var p = Math.min(1, Math.max(0, -dawn.getBoundingClientRect().top / run));
      dawn.style.setProperty('--p', p.toFixed(4));
      top.classList.toggle('is-day', p > 0.5);
    };
    var ask = function () { if (!queued) { queued = true; requestAnimationFrame(draw); } };
    addEventListener('scroll', ask, { passive: true });
    addEventListener('resize', ask);
    draw();
  }

  // 2. Koa chớp mắt, thưa và không đều; dừng khi khuất màn hình.
  if (!calm.matches && 'IntersectionObserver' in window) {
    document.querySelectorAll('[data-blink]').forEach(function (el) {
      var seen = false;
      new IntersectionObserver(function (e) { seen = e[0].isIntersecting; }).observe(el);
      (function next() {
        setTimeout(function () {
          if (seen && !document.hidden) {
            el.classList.add('is-shut');
            setTimeout(function () { el.classList.remove('is-shut'); }, 130);
          }
          next();
        }, 2800 + Math.random() * 3600);
      })();
    });
  }

  // 3. Kéo qua sáu hạng.
  var ranks = document.querySelector('[data-ranks]');
  if (ranks) {
    var slider = ranks.querySelector('.slider');
    var steps = ranks.querySelectorAll('[data-rank]');
    var pick = function () {
      steps.forEach(function (s, k) {
        s.classList.toggle('is-on', k === +slider.value);
        if (k === +slider.value) slider.setAttribute('aria-valuetext', s.querySelector('.rank__name').textContent);
      });
      slider.style.setProperty('--at', slider.value / slider.max);
    };
    slider.addEventListener('input', pick);
    pick();
  }

  // 4. Phòng của Koa: mở đúng ngày hay đêm theo giờ của người xem, như trong app.
  var rooms = document.querySelector('[data-rooms]');
  if (rooms) {
    var set = function (key, value, attr) {
      rooms.setAttribute(key, value);
      rooms.querySelectorAll('[' + attr + ']').forEach(function (b) {
        b.setAttribute('aria-pressed', String(b.getAttribute(attr) === value));
      });
    };
    rooms.addEventListener('click', function (e) {
      var b = e.target.closest('button');
      if (!b) return;
      if (b.hasAttribute('data-pick')) set('data-scene', b.getAttribute('data-pick'), 'data-pick');
      else set('data-time', b.getAttribute('data-light'), 'data-light');
    });
    var hour = new Date().getHours();
    if (hour < 6 || hour >= 18) set('data-time', 'night', 'data-light');
  }

  // 5. Mục lục trang pháp lý: sáng mục đang đọc.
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
