// Điện thoại 3D của trang chủ, máy KHÔNG thương hiệu (Kiệt 01/01/2027: đừng dựng iPhone): màn liền không khoét, cạnh bo tròn, lưng trơn với một ống kính nhỏ nằm phẳng ở góc.
// Cấu tạo: thân máy vẽ bằng WebGL, màn hình là HTML thật nằm đúng vào mặt kính nên bấm được.
// Canvas nằm TRÊN màn hình và không nhận chuột. Chỗ kính nó chỉ cộng thêm ánh phản chiếu (alpha 0), chỗ vỏ thì đục.
// Không có WebGL hay không có script: CSS vẽ một khung phẳng, app vẫn bấm được.
(function () {
  var rig = document.querySelector('[data-rig]');
  if (!rig) return;
  var canvas = rig.querySelector('canvas'), face = rig.querySelector('[data-face]');
  var gl = canvas.getContext('webgl', { antialias: true, alpha: true, premultipliedAlpha: true });
  if (!gl) return;
  var still = matchMedia('(prefers-reduced-motion: reduce)').matches;
  var clamp = function (v, a, b) { return Math.min(b, Math.max(a, v)); };

  // ---- Hình khối. Đơn vị: 1 = 10 cm. Mặt trước nhìn về +z. ----
  var W = 0.719, H = 1.5, D = 0.08, SW = 0.678, SH = SW * 874 / 402, ZF = D / 2 + 0.0005, FAR = 5.6;
  var METAL = 0, FRONT = 1, BACK = 2, LENS = 3;
  var v = [];
  // Viền bo liên tục như máy thật; mỗi điểm kèm pháp tuyến.
  function outline(w, h, r, power, n) {
    var p = [], q, k;
    for (q = 0; q < 4; q++) for (k = 0; k <= n; k++) {
      var a = (q + k / n) * Math.PI / 2, x = Math.cos(a), y = Math.sin(a), e = 2 / power;
      var px = Math.sign(x) * Math.pow(Math.abs(x), e), py = Math.sign(y) * Math.pow(Math.abs(y), e);
      var nx = Math.sign(x) * Math.pow(Math.abs(x), 2 - e), ny = Math.sign(y) * Math.pow(Math.abs(y), 2 - e), l = Math.hypot(nx, ny) || 1;
      p.push([(w / 2 - r) * [1, -1, -1, 1][q] + r * px, (h / 2 - r) * [1, 1, -1, -1][q] + r * py, nx / l, ny / l]);
    }
    return p;
  }
  // Khối dẹt từ z0 tới z1, hai mép bo; `place` đặt khối vào chỗ của nó.
  function slab(line, z0, z1, round, mats, place) {
    var rows = [], k, j, N = 7;
    for (k = 0; k <= N; k++) { var a = k / N * Math.PI / 2; rows.push([round * (1 - Math.sin(a)), z1 - round * (1 - Math.cos(a)), Math.sin(a), Math.cos(a)]); }
    for (k = N; k >= 0; k--) { var b = k / N * Math.PI / 2; rows.push([round * (1 - Math.sin(b)), z0 + round * (1 - Math.cos(b)), Math.sin(b), -Math.cos(b)]); }
    var at = function (row, p) { return [p[0] - p[2] * row[0], p[1] - p[3] * row[0], row[1], p[2] * row[2], p[3] * row[2], row[3]]; };
    var put = function (c, m) { if (place) c = place(c); v.push(c[0], c[1], c[2], c[3], c[4], c[5], m); };
    for (j = 0; j < line.length; j++) {
      var p = line[j], q = line[(j + 1) % line.length];
      for (k = 0; k + 1 < rows.length; k++) {
        var A = at(rows[k], p), B = at(rows[k], q), C = at(rows[k + 1], p), E = at(rows[k + 1], q);
        [A, C, B, B, C, E].forEach(function (c) { put(c, mats[1]); });
      }
      var f0 = at(rows[0], p), f1 = at(rows[0], q), g0 = at(rows[rows.length - 1], p), g1 = at(rows[rows.length - 1], q);
      put([line.cx || 0, line.cy || 0, z1, 0, 0, 1], mats[0]); put(f0, mats[0]); put(f1, mats[0]);
      put([line.cx || 0, line.cy || 0, z0, 0, 0, -1], mats[2]); put(g1, mats[2]); put(g0, mats[2]);
    }
  }
  function move(line, x, y) { var o = line.map(function (p) { return [p[0] + x, p[1] + y, p[2], p[3]]; }); o.cx = x; o.cy = y; return o; }
  slab(outline(W, H, 0.1, 2.15, 22), -D / 2, D / 2, 0.026, [FRONT, METAL, BACK]);
  [[1, 0.2, 0.3]].forEach(function (b) {
    slab(outline(0.022, b[2], 0.0109, 2, 6), -0.01, 0.006, 0.003, [METAL, METAL, METAL], function (c) {
      return [b[0] * (W / 2 + c[2]), c[1] + b[1], -b[0] * c[0], b[0] * c[5], c[4], -b[0] * c[3]];
    });
  });
  slab(move(outline(0.062, 0.062, 0.0309, 2, 16), 0.255, 0.635), -D / 2 - 0.0025, -D / 2 + 0.004, 0.002, [LENS, METAL, LENS]);

  // ---- Ánh sáng: các hộp đèn của cùng studio với cảnh mở đầu, tính thẳng trong shader. ----
  var VS = 'attribute vec3 p,n;attribute float m;uniform mat3 R;uniform vec3 V;varying vec3 P,N,L;varying float M;'
    + 'void main(){P=R*p;N=R*n;L=p;M=m;float w=' + FAR.toFixed(2) + '-P.z;gl_Position=vec4(P.x*V.x,P.y*V.y,w*' + (FAR / 1.2).toFixed(4) + '-' + ((FAR * FAR - 1.44) / 1.2).toFixed(4) + ',w);}';
  var FS = 'precision highp float;varying vec3 P,N,L;varying float M;uniform sampler2D T;uniform float G;'
    + 'float lamp(vec3 r,vec3 c,vec3 u,vec3 v,vec2 h,float s){vec3 n=cross(u,v);float k=dot(r,n);if(abs(k)<1e-4)return 0.;float t=dot(c,n)/k;if(t<=0.)return 0.;vec3 q=r*t-c;vec2 e=1.-smoothstep(h-s,h+s,abs(vec2(dot(q,u),dot(q,v))));return e.x*e.y;}'
    + 'vec3 room(vec3 r,float s){vec3 X=vec3(1,0,0),Y=vec3(0,1,0),Z=vec3(0,0,1);'
    + 'vec3 c=vec3(1.,.9,.8)*3.4*lamp(r,vec3(3.,0,.5),Z,Y,vec2(.55,3.6),.15+s);'
    + 'c+=vec3(.78,.88,1.)*2.8*lamp(r,vec3(-3.,0,.5),Z,Y,vec2(.5,3.6),.15+s);'
    + 'c+=vec3(1.,.96,.92)*2.2*lamp(r,vec3(0,3.,.3),X,Z,vec2(2.,.5),.15+s);'
    + 'c+=vec3(1.)*1.5*lamp(r,vec3(-2.3,.5,2.3),vec3(.7071,0,.7071),Y,vec2(.34,2.1),.05+s);'
    + 'c+=vec3(1.,.86,.72)*1.1*lamp(r,vec3(2.5,-.2,2.1),vec3(.6432,0,-.7657),Y,vec2(.2,2.4),.05+s);'
    + 'c+=vec3(1.,.38,.1)*2.*lamp(r,vec3(.9,-2.6,1.2),X,Z,vec2(1.5,.6),.3+s);'
    + 'return c+vec3(.05,.052,.058)*(1.+r.y*.6)+.03*max(r.z,0.);}'
    + 'float rr(vec2 p,vec2 h,float r){vec2 q=abs(p)-h+r;return length(max(q,0.))+min(max(q.x,q.y),0.)-r;}'
    + 'void main(){vec3 n=normalize(N),e=normalize(P-vec3(0,0,' + FAR.toFixed(2) + ')),r=reflect(e,n);float f=pow(1.-max(dot(-e,n),0.),5.);vec3 c;float a=1.;'
    + 'if(M<.5){c=room(r,.3)*mix(vec3(.50,.49,.48),vec3(1),f);}'
    + 'else if(M<1.5){float px=1.2/G;float d=rr(L.xy,vec2(' + (SW / 2 - 0.0012).toFixed(4) + ',' + (SH / 2 - 0.0012).toFixed(4) + '),.078);'
    + 'a=smoothstep(-px,px,d);c=room(r,.02)*(.045+.955*f)*(1.-.75*a);}'
    + 'else if(M<2.5){vec2 u=vec2(-L.x,L.y-.04)/.34+.5;float g=texture2D(T,clamp(vec2(u.x,1.-u.y),.002,.998)).a;'
    + 'vec3 k=vec3(.0085,.0083,.009)*(.3+1.6*max(dot(n,normalize(vec3(-.5,.6,.9))),0.)+.6*max(dot(n,normalize(vec3(.8,.1,.5))),0.));c=mix(k+room(r,.5)*.014*(1.+6.*f),room(r,.25)*.75+.16,g);}'
    + 'else{vec2 q=L.xy-vec2(.255,.635);float d=length(q);c=vec3(.003)+room(r,.03)*.035;'
    + 'c+=vec3(.012,.016,.03)*(1.-smoothstep(.0,.016,d));}'
    + 'c=c/(1.+c*.32);c=pow(c,vec3(1./2.2));if(M>.5&&M<1.5)c*=mix(.55,1.,a);gl_FragColor=vec4(c,a);}';
  function shader(type, src) { var s = gl.createShader(type); gl.shaderSource(s, src); gl.compileShader(s); if (!gl.getShaderParameter(s, gl.COMPILE_STATUS)) throw new Error(gl.getShaderInfoLog(s)); return s; }
  var prog = gl.createProgram();
  gl.attachShader(prog, shader(gl.VERTEX_SHADER, VS)); gl.attachShader(prog, shader(gl.FRAGMENT_SHADER, FS));
  gl.linkProgram(prog); gl.useProgram(prog);
  gl.bindBuffer(gl.ARRAY_BUFFER, gl.createBuffer()); gl.bufferData(gl.ARRAY_BUFFER, new Float32Array(v), gl.STATIC_DRAW);
  [['p', 3, 0], ['n', 3, 12], ['m', 1, 24]].forEach(function (x) { var l = gl.getAttribLocation(prog, x[0]); gl.enableVertexAttribArray(l); gl.vertexAttribPointer(l, x[1], gl.FLOAT, false, 28, x[2]); });
  var uR = gl.getUniformLocation(prog, 'R'), uV = gl.getUniformLocation(prog, 'V'), uG = gl.getUniformLocation(prog, 'G');
  gl.enable(gl.DEPTH_TEST);
  // Logo trên lưng máy.
  var mark = document.createElement('canvas'), m2 = mark.getContext('2d');
  mark.width = mark.height = 512; m2.translate(256, 256); m2.scale(5.2, 5.2); m2.fill(new Path2D(JSON.parse(document.getElementById('demo-env').textContent).logo));
  gl.bindTexture(gl.TEXTURE_2D, gl.createTexture());
  gl.texImage2D(gl.TEXTURE_2D, 0, gl.RGBA, gl.RGBA, gl.UNSIGNED_BYTE, mark);
  gl.texParameteri(gl.TEXTURE_2D, gl.TEXTURE_WRAP_S, gl.CLAMP_TO_EDGE); gl.texParameteri(gl.TEXTURE_2D, gl.TEXTURE_WRAP_T, gl.CLAMP_TO_EDGE); gl.generateMipmap(gl.TEXTURE_2D); gl.texParameteri(gl.TEXTURE_2D, gl.TEXTURE_MIN_FILTER, gl.LINEAR_MIPMAP_LINEAR);

  // ---- Khung nhìn ----
  var w = 0, h = 0, S = 1, sw = 0, sh = 0, ratio = 1;
  function fit() {
    var nw = rig.clientWidth, nh = rig.clientHeight, r = Math.min(devicePixelRatio || 1, 2);
    if (nw === w && nh === h && r === ratio) return;
    w = nw; h = nh; ratio = r;
    // Chọn bề rộng màn là số nguyên: lúc máy đứng thẳng, chữ nằm đúng điểm ảnh và nét như trang thường.
    var tall = Math.min(h * 0.955, w * 0.93 * H / W), near = FAR / (FAR - ZF);
    sw = Math.round(tall / H * SW * near); S = sw / SW / near; sh = Math.round(SH * S * near);
    canvas.width = Math.round(w * r); canvas.height = Math.round(h * r);
    face.style.width = sw + 'px'; face.style.height = sh + 'px'; face.style.fontSize = sw / 402 * 16 + 'px';
    gl.viewport(0, 0, canvas.width, canvas.height);
    drawn = '';
  }

  var yaw = still ? 0 : -210, pitch = 0, vy = 0, vp = 0, drawn = '';
  function paint() {
    var key = yaw.toFixed(3) + pitch.toFixed(3);
    if (key === drawn) return;
    drawn = key;
    var a = yaw * Math.PI / 180, b = pitch * Math.PI / 180, ca = Math.cos(a), sa = Math.sin(a), cb = Math.cos(b), sb = Math.sin(b);
    // Cột của phép xoay: xoay quanh trục đứng của máy rồi ngả về phía người xem.
    var R = [ca, sb * sa, -cb * sa, 0, cb, sb, sa, -sb * ca, cb * ca];
    gl.clearColor(0, 0, 0, 0); gl.clear(gl.COLOR_BUFFER_BIT | gl.DEPTH_BUFFER_BIT);
    gl.uniformMatrix3fv(uR, false, R); gl.uniform3f(uV, S * FAR * 2 / w, S * FAR * 2 / h, 0); gl.uniform1f(uG, S * ratio);
    gl.drawArrays(gl.TRIANGLES, 0, v.length / 7);

    if (Math.abs(yaw % 360) < 0.02 && Math.abs(pitch) < 0.02) { face.style.transform = 'translate(' + Math.round((w - sw) / 2) + 'px,' + Math.round((h - sh) / 2) + 'px)'; }
    else {
      var col = function (x, y, z, one) {
        var X = R[0] * x + R[3] * y + R[6] * z, Y = R[1] * x + R[4] * y + R[7] * z, q = one * FAR - (R[2] * x + R[5] * y + R[8] * z);
        return [w / 2 * q + S * FAR * X, h / 2 * q - S * FAR * Y, 0, q].map(function (t) { return (t / FAR).toFixed(9); });
      };
      face.style.transform = 'matrix3d(' + [].concat(col(SW / sw, 0, 0, 0), col(0, -SH / sh, 0, 0), [0, 0, 1, 0], col(-SW / 2, SH / 2, ZF, 1)).join() + ')';
    }
    face.style.visibility = R[8] > 0.06 ? '' : 'hidden';
  }

  // ---- Cầm trong tay: kéo để xoay, chuột ở đâu máy nghiêng theo đó, chạm vào màn thì máy quay thẳng lại để bấm. ----
  var drag = null, idle = 0, mx = 0, my = 0, mouse = false, over = false, used = false, quiet = false;
  addEventListener('pointermove', function (e) {
    if (e.pointerType !== 'mouse' || drag) return;
    var r = rig.getBoundingClientRect(); mouse = true;
    mx = clamp((e.clientX - r.left - w / 2) / innerWidth * 2, -1, 1); my = clamp((e.clientY - r.top - h / 2) / innerHeight * 2, -1, 1);
    over = Math.abs(e.clientX - r.left - w / 2) < sw / 2 + 14 && Math.abs(e.clientY - r.top - h / 2) < sh / 2 + 14;
  }, { passive: true });
  rig.addEventListener('pointerdown', function (e) { if (e.button) return; quiet = false; drag = { x: e.clientX, y: e.clientY, t: e.timeStamp, id: e.pointerId, on: false }; });
  rig.addEventListener('pointermove', function (e) {
    if (!drag || e.pointerId !== drag.id) return;
    var dx = e.clientX - drag.x, dy = e.clientY - drag.y;
    if (!drag.on) {
      if (Math.abs(dx) < 9 || Math.abs(dx) < Math.abs(dy)) return;
      drag.on = true; quiet = true; rig.setPointerCapture(e.pointerId); rig.classList.add('is-held', 'is-touched');
    }
    var dt = Math.max(0.008, (e.timeStamp - drag.t) / 1000);
    yaw += dx * 0.42; vy = clamp(dx * 0.42 / dt, -700, 700);
    if (e.pointerType === 'mouse') pitch = clamp(pitch + dy * 0.2, -38, 38);
    drag.x = e.clientX; drag.y = e.clientY; drag.t = e.timeStamp;
  });
  ['pointerup', 'pointercancel', 'lostpointercapture'].forEach(function (n) {
    addEventListener(n, function (e) {
      if (!drag || e.pointerId !== drag.id) return;
      if (drag.on) { if (e.timeStamp - drag.t > 90) vy = 0; idle = performance.now() + 1500; over = false; }
      drag = null; rig.classList.remove('is-held');
    });
  });
  // Kéo xong thả tay không được tính là bấm nút.
  rig.addEventListener('click', function (e) { if (quiet) { e.preventDefault(); e.stopPropagation(); quiet = false; } }, true);
  rig.addEventListener('dragstart', function (e) { e.preventDefault(); });
  // Bấm nút nào máy lún nhẹ về phía đó.
  face.addEventListener('click', function (e) {
    used = true; over = true;
    if (still || !e.detail) return;
    var r = rig.getBoundingClientRect();
    vy += (e.clientX - r.left - w / 2) / sw * 42; vp += (e.clientY - r.top - h / 2) / sh * 30;
  });
  // Đổi chương ở lời dẫn: máy xoay trọn một vòng rồi dừng ở màn mới.
  addEventListener('ascnd:chapter', function () { used = true; idle = 0; if (!still) yaw -= 360; });

  var live = false, last = 0;
  function frame(now) {
    if (!live) return;
    requestAnimationFrame(frame);
    var dt = Math.min(0.033, (now - last) / 1000 || 0.016); last = now;
    fit();
    if (!drag || !drag.on) {
      if (now < idle) { var fr = Math.exp(-dt * 2.2); yaw += vy * dt; vy *= fr; vp = 0; }
      else {
        var r = rig.getBoundingClientRect(), p = still ? 1 : clamp((innerHeight * 1.02 - r.top) / (innerHeight * 0.7), 0, 1);
        var flat = still || over || (used && !mouse) || face.contains(document.activeElement) && !mouse;
        var ty = -210 * (1 - p * p * (3 - 2 * p)) + (flat ? 0 : mouse ? 13 * mx - 9 : -11 + Math.sin(now / 1900) * 5), tp = flat ? 0 : mouse ? 7 * my : Math.sin(now / 2500) * 2;
        if (idle) { yaw -= 360 * Math.round((yaw - ty) / 360); idle = 0; }
        vy += ((ty - yaw) * 62 - vy * 14.5) * dt; vp += ((tp - pitch) * 62 - vp * 14.5) * dt;
        yaw += vy * dt; pitch += vp * dt;
        if (flat && p === 1 && Math.abs(yaw) < 0.03 && Math.abs(vy) < 0.3 && Math.abs(pitch) < 0.03) { yaw = 0; pitch = 0; vy = 0; vp = 0; }
      }
    }
    paint();
  }
  canvas.addEventListener('webglcontextlost', function () { live = false; rig.classList.remove('is-3d'); face.removeAttribute('style'); });
  rig.classList.add('is-3d');
  fit(); paint();
  new IntersectionObserver(function (es) {
    var on = es[0].isIntersecting;
    if (on && !live && rig.classList.contains('is-3d')) { live = true; last = 0; requestAnimationFrame(frame); } else if (!on) live = false;
  }, { rootMargin: '25% 0px' }).observe(rig);
})();
