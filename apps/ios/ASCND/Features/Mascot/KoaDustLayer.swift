import ASCNDCore
import SwiftUI

/// Vẽ đoạn diễn dọn bụi (cảnh B, `KoaRepairScene.Dust`): bụi bám của cảnh (kệ, bảng, mặt bục — khăn lau qua đâu sạch
/// đấy), mạng nhện, bụi trên lá, hạt bụi lơ lửng, xô, bọt, đồ cầm tay, bọt dính Koa, lốc xoáy, sao, lấp lánh, vòng tròn
/// khép. Toạ độ như các món khác: px ảnh phòng của storyboard quy về toạ độ phòng (`KoaRepairScene.room`).
extension KoaRepairLayer {
  typealias D = KoaRepairScene.Dust

  static func col(_ hex: UInt32, _ o: Double = 1) -> Color {
    Color(red: Double(hex >> 16 & 0xFF) / 255, green: Double(hex >> 8 & 0xFF) / 255, blue: Double(hex & 0xFF) / 255).opacity(o)
  }

  static func circle(_ p: CGPoint, _ r: Double) -> Path { Path(ellipseIn: CGRect(x: p.x - r, y: p.y - r, width: 2 * r, height: 2 * r)) }

  // MARK: phía sau Koa

  func drawDustBehind(_ c: inout GraphicsContext, _ shots: [KoaRepairScene.Shot], index i: Int, molds: DustMolds) {
    let s = shots[i], d = s.dust, o = 1 - d.clean
    // màng xám cả phòng
    if d.grey > 0.002 {
      c.fill(Path(CGRect(x: -600, y: -Self.above - 200, width: StudioScene.width + 1200, height: 1400)), with: .color(Self.col(0x7D7464, d.grey)))
    }
    if o > 0.002 {
      var holes: [KoaRepairScene.DustRegion: [CGPoint]] = [:]
      for k in 0...i {
        if let w = shots[k].dust.wipe, let p = shots[k].dust.paw { holes[w, default: []].append(CGPoint(x: p.x, y: p.y)) }
      }
      grime(&c, D.shelfRegionPx, holes[.shelf] ?? [], o, seed: 1, mold: molds.shelf)
      grime(&c, D.boardRegionPx, holes[.board] ?? [], o, seed: 2, mold: molds.board)
      stageGrime(&c, holes[.stage] ?? [], o)
      if d.webOn { cobweb(&c, at: Self.r(D.webPx.x, D.webPx.y), sx: -1, o) }
      // hai mạng nhện mắc ở góc tường: phòng rộng ra thì góc cũng lùi ra
      let left = Self.r(0, 1000), right = Self.r(1258, 820)
      cobweb(&c, at: CGPoint(x: left.x - frame.reach, y: left.y), sx: 1, o)
      cobweb(&c, at: CGPoint(x: right.x + frame.reach, y: right.y), sx: -1, o)
      // bụi trên lá: lắc theo cú phủi, mỏng dần
      let pg = d.plantDust * o
      if pg > 0.01 {
        var g = SplitMix(seed: 5)
        let pivot = Self.r(D.plantPx.x, 1840), area = Self.r(D.plantPx.x - 210, D.plantPx.y - 170)
        let box = Path(CGRect(x: area.x, y: area.y, width: Self.len(420), height: Self.len(290)))
        var pc = c
        pc.opacity = pg
        pc.clip(to: box)
        pc.drawLayer { layer in
          layer.fill(box, with: .color(Self.col(0x7F7564, 0.4)))
          var cc = layer
          cc.translateBy(x: pivot.x, y: pivot.y)
          cc.rotate(by: .degrees(d.plantSway))
          cc.translateBy(x: -pivot.x, y: -pivot.y)
          for _ in 0..<60 {
            let p = Self.r(D.plantPx.x - 190 + 380 * g.unit(), D.plantPx.y - 150 + 250 * g.unit())
            cc.fill(Self.circle(p, Self.len(4 + 5 * g.unit())), with: .color(Self.col(0xA69B88, 0.75)))
          }
          Self.cut(&layer, to: molds.plant)
        }
      }
      // hạt bụi lơ lửng
      for k in 0..<22 {
        let ph = Double(k) * 0.37
        let x = (90 + Double(k) * 57 + 40 * sin(d.t * 0.6 + ph * 3)).truncatingRemainder(dividingBy: 1260)
        let y = 420 + Double(k * 131 % 1600) + 40 * sin(d.t * 0.5 + ph)
        c.fill(Self.circle(Self.r(x, y), Self.len(Double(4 + k % 3))), with: .color(.white.opacity(0.4 * o)))
      }
    }
    if d.bucket > 0 { bucket(&c, d.bucket, bubbling: d.bubbling) }
    // khăn / chổi đúng chỗ → bụi bay ra từ chỗ ấy
    if let w = d.wipe, w != .stage, let p = d.paw {
      drawDustPuff(&c, CGPoint(x: p.x, y: p.y), u: (d.t * 1.4).truncatingRemainder(dividingBy: 1))
    }
    // cận cảnh kệ: ván ngay sau khăn bóng lên + lấp lánh
    if 9.3 <= d.t, d.t < 9.95, let p = d.paw {
      let u = KoaRepairScene.seg(d.t, 9.35, 9.9), l = Self.len
      var sheen = Path()
      sheen.move(to: CGPoint(x: p.x + l(-90 + 120 * u), y: p.y - l(30)))
      sheen.addLine(to: CGPoint(x: p.x + l(-74 + 120 * u), y: p.y - l(30)))
      sheen.addLine(to: CGPoint(x: p.x + l(-100 + 120 * u), y: p.y + l(30)))
      sheen.addLine(to: CGPoint(x: p.x + l(-116 + 120 * u), y: p.y + l(30)))
      sheen.closeSubpath()
      c.fill(sheen, with: .color(.white.opacity(0.7)))
      Self.drawSpark(&c, at: CGPoint(x: p.x - l(40), y: p.y - l(40)), r: l(22 * sin(.pi * KoaRepairScene.seg(d.t, 9.5, 9.9))))
    }
  }

  private func grime(_ c: inout GraphicsContext, _ rg: (x: Double, y: Double, w: Double, h: Double), _ holes: [CGPoint], _ o: Double, seed: UInt64,
                     mold: [KoaPaint.Op]) {
    let l = Self.len, origin = Self.r(rg.x, rg.y), pad = l(40)
    var outer = c
    outer.opacity = o
    // cắt vào đúng vùng đồ vật TRƯỚC khi mở lớp: lớp không có khung thì mỗi lớp là một ảnh tạm to bằng cả màn, bảy lớp
    // một khung làm cảnh đứng hình vài giây (đo 21/12 trên máy ảo)
    let area = CGRect(x: origin.x - pad, y: origin.y - pad, width: l(rg.w) + 2 * pad, height: l(rg.h) + 2 * pad)
    outer.clip(to: Path(area))
    outer.drawLayer { g in
      g.fill(Path(area), with: .color(Self.col(0x7F7564, 0.62)))
      var r = SplitMix(seed: seed)
      for _ in 0..<Int(rg.w * rg.h / 2500) {
        let p = Self.r(rg.x + rg.w * r.unit(), rg.y + rg.h * r.unit())
        g.fill(Self.circle(p, l(5 + 9 * r.unit())), with: .color(Self.col(0x9D927F, 0.4 + 0.4 * r.unit())))
      }
      Self.cut(&g, to: mold)
      g.blendMode = .destinationOut
      for p in holes { g.fill(Self.circle(p, l(95)), with: .color(.black)) }
    }
  }

  /// Chỉ giữ phần của lớp nằm trong hình đồ vật.
  static func cut(_ g: inout GraphicsContext, to mold: [KoaPaint.Op]) {
    var m = g
    m.blendMode = .destinationIn
    m.drawLayer { KoaCanvas.draw(mold, in: &$0) }
  }

  private func stageGrime(_ c: inout GraphicsContext, _ holes: [CGPoint], _ o: Double) {
    // đúng mặt bục của phòng (elip 137 × 31 quanh (195, 412)), chừa vành đèn — trước phủ tràn ra ngoài mép
    let l = Self.len, top = Path(ellipseIn: CGRect(x: 195 - 131, y: 412 - 27, width: 262, height: 54))
    var outer = c
    outer.opacity = o
    outer.clip(to: top)
    outer.drawLayer { g in
      g.fill(top, with: .color(Self.col(0x8F8574, 0.4)))
      var r = SplitMix(seed: 9)
      for _ in 0..<40 {
        let p = Self.r(616 - 480 + 960 * r.unit(), 2010 - 70 + 140 * r.unit())
        let rx = l(8 + 12 * r.unit()), ry = l(4 + 4 * r.unit())
        g.fill(Path(ellipseIn: CGRect(x: p.x - rx, y: p.y - ry, width: 2 * rx, height: 2 * ry)), with: .color(Self.col(0x9D927F, 0.6)))
      }
      g.blendMode = .destinationOut
      for p in holes { g.fill(Self.circle(p, l(120)), with: .color(.black)) }
    }
  }

  /// Mạng nhện góc (đơn vị storyboard, góc ở `at`, lật ngang khi `sx` = −1).
  func cobweb(_ c: inout GraphicsContext, at p: CGPoint, sx: Double, _ o: Double, angle: Double = 0, scale: Double = 1) {
    guard o > 0.01 else { return }
    var g = c
    g.opacity = o
    g.translateBy(x: p.x, y: p.y)
    g.rotate(by: .degrees(angle))
    let k = Self.len(1) * scale
    g.scaleBy(x: k * sx, y: k)
    var w = Path()
    for (x, y) in [(130.0, 0.0), (0, 130), (100, 100), (125, 55), (55, 125)] { w.move(to: .zero); w.addLine(to: CGPoint(x: x, y: y)) }
    for (a, b) in [(34.0, 27.0), (76, 62), (118, 98)] {
      w.move(to: CGPoint(x: a, y: 0)); w.addQuadCurve(to: CGPoint(x: 0, y: a), control: CGPoint(x: b, y: b))
    }
    g.stroke(w, with: .color(Self.col(0xECE8DF)), lineWidth: 3)
  }

  private func bucket(_ c: inout GraphicsContext, _ k: Double, bubbling: Double?) {
    var g = c
    let p = Self.r(D.bucketPx.x, D.bucketPx.y), s = Self.len(1) * k
    g.translateBy(x: p.x, y: p.y)
    g.scaleBy(x: s, y: s)
    let blue = Self.col(0x2F6FB5)
    g.fill(Path(ellipseIn: CGRect(x: -120, y: -14, width: 240, height: 40)), with: .color(Self.col(0x3B2B1C, 0.2)))
    var body = Path()
    body.move(to: CGPoint(x: -100, y: -150)); body.addLine(to: CGPoint(x: -82, y: 0))
    body.addQuadCurve(to: CGPoint(x: 82, y: 0), control: CGPoint(x: 0, y: 18)); body.addLine(to: CGPoint(x: 100, y: -150)); body.closeSubpath()
    g.fill(body, with: .color(Self.col(0x4A9BE0)))
    g.stroke(body, with: .color(blue), lineWidth: 6)
    var band = Path(); band.move(to: CGPoint(x: -96, y: -112)); band.addLine(to: CGPoint(x: 96, y: -112))
    g.stroke(band, with: .color(blue.opacity(0.6)), lineWidth: 5)
    let rim = Path(ellipseIn: CGRect(x: -100, y: -174, width: 200, height: 48))
    g.fill(rim, with: .color(Self.col(0xBFE6FF)))
    g.stroke(rim, with: .color(blue), lineWidth: 6)
    var handle = Path(); handle.move(to: CGPoint(x: -100, y: -150)); handle.addQuadCurve(to: CGPoint(x: 100, y: -150), control: CGPoint(x: 0, y: -290))
    g.stroke(handle, with: .color(Self.col(0x8A8F99)), lineWidth: 7)
    if let b = bubbling {
      var r = SplitMix(seed: 11)
      for i in 0..<14 {
        let ph = (b * 3 + Double(i) * 0.37).truncatingRemainder(dividingBy: 1)
        let x = -80 + 160 * r.unit(), rr = (8 + 10 * r.unit()) * (0.4 + ph)
        let circle = Self.circle(CGPoint(x: x, y: -160 - 70 * ph), rr)
        g.fill(circle, with: .color(.white.opacity(1 - ph)))
        g.stroke(circle, with: .color(Self.col(0xCFE3F0, 1 - ph)), lineWidth: 2)
      }
    }
  }

  private func drawDustPuff(_ c: inout GraphicsContext, _ p: CGPoint, u: Double) {
    guard u > 0, u < 1 else { return }
    for k in 0..<3 {
      let a = Double(k) * 1.3 + 0.4, d = Self.len(70 * KoaRepairScene.eout(u))
      let r = Self.len(Double(16 + 8 * (k % 3)) * (0.6 + 0.8 * u))
      c.fill(Self.circle(CGPoint(x: p.x + cos(a) * d, y: p.y + sin(a) * d * 0.6 - Self.len(60 * u)), r), with: .color(Self.col(0xE0D8C9, 0.75 * (1 - u))))
    }
  }

  // MARK: phía trước Koa

  func drawDustFront(_ c: inout GraphicsContext, _ s: KoaRepairScene.Shot, mouth: CGPoint?) {
    let d = s.dust, l = Self.len
    if let p = d.webFall {
      cobweb(&c, at: CGPoint(x: p.x - l(60), y: p.y - l(40)), sx: 1, d.webAlpha, angle: d.webAngle, scale: 1.1)
    }
    if d.pour, let m = mouth {                             // dòng nước từ miệng bình xuống mặt nước của xô
      let to = CGPoint(x: m.x + l(6), y: Self.r(0, D.bucketPx.y - 150).y)
      var w = Path(); w.move(to: m); w.addQuadCurve(to: to, control: CGPoint(x: m.x + l(4), y: (m.y + to.y) / 2))
      c.stroke(w, with: .color(Self.col(0x7FD6FF, 0.9)),
               style: StrokeStyle(lineWidth: l(12), lineCap: .round, dash: [l(26), l(14)], dashPhase: CGFloat(-d.t * 260) * CGFloat(l(1))))
    }
    if let a = d.spin {                                    // xoay: bọt văng ra, vệt gió
      let u = d.spinU
      var r = SplitMix(seed: 31)
      for _ in 0..<16 {
        let ang = 2 * .pi * r.unit(), dd = l(120 + 520 * u * (0.6 + 0.6 * r.unit()))
        let p = CGPoint(x: s.x + cos(ang) * dd, y: s.feet - l(260) + sin(ang) * dd * 0.7)
        let blob = Self.circle(p, l(26 * (1 - u) + 6))
        c.fill(blob, with: .color(.white.opacity(1 - u * 0.8)))
        c.stroke(blob, with: .color(Self.col(0xD6E6F2, 1 - u * 0.8)), lineWidth: l(3))
      }
      for k in 0..<3 {
        var w = Path()
        let y = s.feet - l(120 + 140 * Double(k))
        w.move(to: CGPoint(x: s.x - l(230), y: y))
        w.addQuadCurve(to: CGPoint(x: s.x + l(230), y: y), control: CGPoint(x: s.x, y: y + l(-60 + 20 * Double(k))))
        c.stroke(w, with: .color(.white.opacity(0.7 * sin(.pi * u))), style: StrokeStyle(lineWidth: l(10), lineCap: .round))
      }
      _ = a
    }
    foam(&c, t: d.t)
    if let tw = d.twinkle {                                // lấp lánh khắp phòng
      let pts: [(Double, Double, Double)] = [(200, 500, 46), (1080, 620, 40), (240, 1450, 36), (1150, 1250, 34), (160, 2000, 40),
                                             (1100, 2050, 44), (640, 1100, 30)]
      for (i, q) in pts.enumerated() {
        let u = KoaRepairScene.seg(tw, Double(i) * 0.07, Double(i) * 0.07 + 1.6)
        if u > 0, u < 1 { Self.drawSpark(&c, at: Self.r(q.0, q.1), r: l(q.2 * sin(.pi * u))) }
      }
    }
  }

  /// Kết kiểu phim hoạt hình: vòng tròn khép dần quanh mặt Koa đang nháy mắt, dừng quanh mặt rồi đóng hẳn.
  /// Tâm (mặt Koa, toạ độ phòng) và bán kính của vòng tròn; `nil` khi chưa tới lúc khép.
  static func iris(_ s: KoaRepairScene.Shot) -> (center: CGPoint, radius: Double)? {
    guard let u = s.dust.iris else { return nil }
    let ease = KoaRepairScene.ease, seg = KoaRepairScene.seg
    let px = u < 0.72 ? KoaRepairScene.lerp(1700, 240, ease(seg(u, 0, 0.55))) : 240 * (1 - ease(seg(u, 0.72, 1)))
    let rad = px / KoaRepairScene.pxPerUnit / max(1, s.camera.zoom)
    return (CGPoint(x: s.x, y: s.feet - KoaRoomMap.heroWidth * s.scale * KoaMath.aspect * 0.6), rad)
  }
}

/// Màn đen của vòng tròn khép, có lỗ tròn quanh mặt Koa. Vẽ ở cấp phòng (`MascotRoomView`), ngoài camera và mặt nạ
/// mờ hai đầu của sân khấu: vẽ trong sân khấu thì phòng mới (tường cao, sàn dài) lộ ra trên và dưới màn đen
/// (04/12, Kiệt thấy cảnh còn theo tỷ lệ phòng cũ). Tâm đi qua `KoaRepairCamera.project`.
struct KoaIrisShape: Shape {
  var center: CGPoint
  var radius: Double

  func path(in rect: CGRect) -> Path {
    var p = Path(rect.insetBy(dx: -4000, dy: -4000))
    p.addEllipse(in: CGRect(x: center.x - radius, y: center.y - radius, width: 2 * radius, height: 2 * radius))
    return p
  }
}

extension KoaRepairLayer {

  /// Một bong bóng xà phòng (toạ độ phòng).
  static func bubble(_ c: inout GraphicsContext, _ p: CGPoint, _ r: Double, sheen: Bool) {
    guard r > 0.3 else { return }
    let disk = circle(p, r)
    c.fill(disk, with: .radialGradient(Gradient(stops: [.init(color: .white, location: 0), .init(color: col(0xF5FAFF), location: 0.62),
                                                        .init(color: col(0xCFE4F5), location: 1)]),
                                       center: CGPoint(x: p.x - r * 0.2, y: p.y - r * 0.24), startRadius: 0, endRadius: r * 1.4))
    c.stroke(disk, with: .color(col(0xC3DAEE)), lineWidth: max(0.4, r * 0.03))
    var hi = c
    hi.translateBy(x: p.x - r * 0.38, y: p.y - r * 0.4)
    hi.rotate(by: .degrees(-35))
    hi.fill(Path(ellipseIn: CGRect(x: -r * 0.24, y: -r * 0.13, width: r * 0.48, height: r * 0.26)), with: .color(.white))
    c.fill(circle(CGPoint(x: p.x - r * 0.12, y: p.y - r * 0.58), r * 0.05), with: .color(.white))
    if sheen {                                             // ánh cầu vồng mỏng ở mép dưới-phải
      var arc = Path()
      arc.addArc(center: p, radius: r * 0.82, startAngle: .degrees(20), endAngle: .degrees(110), clockwise: false)
      c.stroke(arc, with: .linearGradient(Gradient(colors: [col(0xFFB3D1), col(0xFFF1A8), col(0xA8F0FF)]),
                                          startPoint: CGPoint(x: p.x - r, y: p.y - r), endPoint: CGPoint(x: p.x + r, y: p.y + r)),
               style: StrokeStyle(lineWidth: r * 0.09, lineCap: .round))
    }
  }

  /// Bọt: cột bọt phụt lên từ miệng xô → lan ngang phủ kín → vỡ từng bong bóng (vòng nổ + giọt); bong bóng nhỏ bay lên.
  private func foam(_ c: inout GraphicsContext, t: Double) {
    let T = D.T, l = Self.len
    let erupt = T["erupt"]!, full = T["full"]!, dissolve = T["dissolve"]!, spin = T["spin"]!
    if erupt <= t, t < dissolve + 1.2 {
      let seg = KoaRepairScene.seg, ease = KoaRepairScene.ease
      let base = ease(seg(t, full - 0.3, full)) * (1 - ease(seg(t, dissolve, dissolve + 0.3)))
      if base > 0 {
        c.fill(Path(CGRect(x: -400, y: -Self.above - 400, width: StudioScene.width + 800, height: 1800)), with: .color(Self.col(0xF4F9FE, base)))
      }
      var r = SplitMix(seed: 21)
      let ox = D.bucketPx.x, oy = D.bucketPx.y - 160
      for i in 0..<230 {
        let x = -120 + 1500 * r.unit(), y = -120 + 2976 * r.unit()
        let rad = (40 + 110 * r.unit()) * (i % 5 == 0 ? 1.15 : 1)
        let up = KoaRepairScene.clamp((oy - y) / 1900), side = KoaRepairScene.clamp(abs(x - ox) / 900), down = KoaRepairScene.clamp((y - oy) / 700)
        let born = erupt + 0.32 * up + 0.5 * side + 0.45 * down + 0.1 * r.unit()
        let pop = dissolve + 0.95 * r.unit()
        guard t >= born, t < pop + 0.22 else { continue }
        let g = KoaRepairScene.backOut(seg(t, born, born + 0.26), 1.6), wob = 1 + 0.03 * sin(t * 9 + Double(i))
        if t < pop {
          Self.bubble(&c, Self.r(x + 6 * sin(t * 3 + Double(i)), y - 30 * seg(t, born, dissolve)), l(rad * g * wob), sheen: i % 3 == 0)
        } else {
          let q = seg(t, pop, pop + 0.22), p = Self.r(x, y)
          Self.bubble(&c, p, l(rad * (1 - min(1, q * 3))), sheen: false)
          c.stroke(Self.circle(p, l(rad * (0.6 + 0.7 * q))), with: .color(Self.col(0xE4F1FB, 1 - q)), lineWidth: l(6 * (1 - q)))
          for a in [0.6, 2.3, 4.2] {
            let dp = CGPoint(x: p.x + cos(a) * l(rad * (0.7 + q)), y: p.y + sin(a) * l(rad * (0.7 + q)) + l(60 * q * q))
            c.fill(Self.circle(dp, l(6 * (1 - q))), with: .color(Self.col(0xDDEFFC)))
          }
        }
      }
    }
    if dissolve + 0.3 <= t, t < spin {                     // bong bóng nhỏ bay lên lấp lánh sau khi bọt tan
      var r = SplitMix(seed: 8)
      for i in 0..<14 {
        let t0 = dissolve + 0.3 + 0.8 * r.unit(), x0 = 80 + 1100 * r.unit(), y0 = 1500 + 900 * r.unit(), rr = 14 + 14 * r.unit()
        let u = KoaRepairScene.seg(t, t0, t0 + 2.2)
        guard u > 0, u < 1 else { continue }
        var g = c
        g.opacity = 1 - u
        Self.bubble(&g, Self.r(x0 + 30 * sin(u * 8 + Double(i)), y0 - 900 * u), l(rr), sheen: true)
      }
    }
  }

  // MARK: đồ cầm tay (hình 480 của storyboard, vẽ trong hình 240 của Koa: phóng 0,5)

  static func drawCloth(_ c: inout GraphicsContext) {
    var p = Path()
    p.move(to: CGPoint(x: -34, y: -10))
    p.addQuadCurve(to: CGPoint(x: 30, y: -14), control: CGPoint(x: -6, y: -24))
    p.addQuadCurve(to: CGPoint(x: 38, y: 40), control: CGPoint(x: 44, y: 10))
    p.addQuadCurve(to: CGPoint(x: 8, y: 70), control: CGPoint(x: 30, y: 62))
    p.addQuadCurve(to: CGPoint(x: -30, y: 60), control: CGPoint(x: -14, y: 74))
    p.addQuadCurve(to: CGPoint(x: -34, y: -10), control: CGPoint(x: -46, y: 30))
    c.fill(p, with: .color(col(0xFFCF4A)))
    var f = Path()
    for (y0, y1) in [(4.0, -6.0), (24, 14), (44, 36)] {
      f.move(to: CGPoint(x: -25, y: y0)); f.addQuadCurve(to: CGPoint(x: 31, y: y0 - 2), control: CGPoint(x: 2, y: y1))
    }
    c.stroke(f, with: .color(col(0xF4BC2C)), style: StrokeStyle(lineWidth: 3, lineCap: .round))
  }

  /// Chổi lông gà: cán gỗ dài `length` + túm lông hồng-vàng.
  static func drawDuster(_ c: inout GraphicsContext, length L: Double) {
    c.fill(Path(roundedRect: CGRect(x: -6, y: -L, width: 12, height: L + 16), cornerRadius: 6), with: .color(col(0xB07A43)))
    c.fill(Path(roundedRect: CGRect(x: -6, y: -L, width: 4, height: L + 16), cornerRadius: 2), with: .color(col(0xCC9660)))
    c.fill(Path(roundedRect: CGRect(x: -9, y: -L - 8, width: 18, height: 12), cornerRadius: 4), with: .color(col(0x7E8A97)))
    for (dx, dy, r, hex) in [(-16.0, 6.0, -28.0, UInt32(0xF7A7C0)), (16, 6, 28, 0xF7A7C0), (-8, 0, -12, 0xFFD36E), (8, 0, 12, 0xFFD36E),
                             (0, -6, 0, 0xFBC2D4)] {
      var g = c
      g.translateBy(x: dx, y: -L - 10)
      g.rotate(by: .degrees(r))
      g.fill(Path(ellipseIn: CGRect(x: -14, y: -24 + dy - 36, width: 28, height: 72)), with: .color(col(hex)))
    }
  }

  /// Bình nước lau nhà: thân xanh bạc hà, nhãn bong bóng, nắp xanh đậm; miệng bình ở (0, −150).
  static func drawBottle(_ c: inout GraphicsContext) {
    let body = Path(roundedRect: CGRect(x: -36, y: -110, width: 72, height: 130), cornerRadius: 22)
    c.fill(body, with: .color(col(0x8EE0C8)))
    c.stroke(body, with: .color(col(0x4DB89A)), lineWidth: 4)
    c.fill(Path(roundedRect: CGRect(x: -28, y: -80, width: 56, height: 54), cornerRadius: 10), with: .color(.white.opacity(0.9)))
    for (x, y, r) in [(-8.0, -56.0, 10.0), (10, -48, 7), (4, -66, 5)] { c.fill(circle(CGPoint(x: x, y: y), r), with: .color(col(0x9FD8FF))) }
    c.fill(Path(roundedRect: CGRect(x: -16, y: -138, width: 32, height: 30), cornerRadius: 6), with: .color(col(0x2F6FB5)))
    c.fill(Path(roundedRect: CGRect(x: -7, y: -152, width: 14, height: 16), cornerRadius: 4), with: .color(col(0x2F6FB5)))
    c.fill(Path(roundedRect: CGRect(x: -30, y: -104, width: 10, height: 110), cornerRadius: 5), with: .color(.white.opacity(0.35)))
  }

  /// Bọt dính trên đầu, má, cằm, bụng, tay (toạ độ hình 240 của Koa; storyboard đo ở hình 480).
  static func drawFoamOnKoa(_ c: inout GraphicsContext, _ o: KoaRender.Options, k: Double) {
    guard k > 0.01 else { return }
    let a = KoaRender.anchors(o)
    let top = a["head_top_fur"] ?? (120, 48), nose = a["nose"] ?? (120, 105), paw = KoaRender.paws(o).right ?? (190, 238)
    let spots: [(Double, Double, Double)] = [(top.x, top.y - 3, 23), (top.x - 23, top.y + 7, 15), (top.x + 22, top.y + 5, 13),
                                             (nose.x + 35, nose.y + 17, 13), (nose.x - 2, nose.y + 42, 15), (120, 210, 22), (105, 220, 14),
                                             (paw.x, paw.y - 2, 15)]
    for (x, y, r) in spots {
      let rr = r * k
      for (dx, dy, s) in [(0.8, 0.3, 0.6), (-0.7, 0.4, 0.55), (0.0, 0.0, 1.0)] {
        bubble(&c, CGPoint(x: x + dx * rr, y: y + dy * rr), rr * s, sheen: s == 1)
      }
    }
  }
}

/// Góc 3/4 từ trên cao (cảnh B, 18,65–20,75 s; Kiệt 06/11 thay góc từ trần): máy đặt cao một phía, chếch xuống — bục
/// thành elip có thành bên, sàn gỗ chạy xa dần; vệt sạch hình số 8 Koa trượt ra trên lớp bụi. Vẽ phủ cả màn (khung
/// storyboard 1260 × 2736), Koa là Koa thật của bộ vẽ.
struct KoaDustHighAngle: View {
  let shots: [KoaRepairScene.Shot]
  let index: Int
  /// Đồ Koa đang mặc, đúng như Koa của sân khấu (`MascotRoomView.sceneWorn`).
  var worn: KoaFlags.Worn = [:]
  var build = 0
  /// Căn phòng đang hiện: góc này dùng đúng sàn, thảm và sân khấu của phòng (23/12; trước đó vẽ riêng một phòng tím).
  var room = StudioScene.Options()
  /// Khung phòng trên màn; màn rộng thì sàn và tường vẽ tiếp hai bên, bục vẫn trọn trong khung.
  var frame: KoaRoomFrame?

  var body: some View {
    Canvas { ctx, size in
      let s = shots[index], d = s.dust
      guard let pos = d.high else { return }
      let D = KoaRepairScene.Dust.self, H = D.high
      // màn rộng: khung hẹp theo chiều cao nên lại gần thêm một phần ba, bục không quá nhỏ giữa màn
      let wide = (frame?.side ?? 0) > 0
      let k = wide ? Double(frame?.scene ?? size.width) / 1260 * 1.32 : Double(size.width) / 1260
      let ink = RoomGround.overhead(room)
      var c = ctx
      c.translateBy(x: (Double(size.width) - 1260 * k) / 2, y: 0)
      c.scaleBy(x: k, y: k)
      c.translateBy(x: 0, y: (Double(size.height) / k - 2736) / 2)
      // máy trôi nhẹ theo Koa
      let me = D.highPos(pos.x, pos.y)
      let u = KoaRepairScene.seg(d.t, 18.65, 20.75), rot = 2.5 - 5 * u, z = 1.22 + 0.06 * sin(.pi * u)
      let px = KoaRepairScene.lerp(640, me.x, 0.6), py = KoaRepairScene.lerp(1500, me.y - 200, 0.25)
      c.translateBy(x: 630, y: 1368); c.rotate(by: .degrees(rot)); c.scaleBy(x: z, y: z); c.translateBy(x: -px, y: -py)
      func col(_ hex: UInt32, _ o: Double = 1) -> Color { KoaRepairLayer.col(hex, o) }
      let out = wide ? 1200.0 : 0   // vẽ thêm ra hai bên (đơn vị storyboard)
      floor(&c, ink, out: out)
      furniture(&c, ink, out: out)
      // thảm rồi sân khấu: chính hình sân khấu của phòng, kéo dọc cho hợp góc nhìn từ trên
      if let rug = ink.rug {
        func mat(_ k: Double, _ dy: Double = 0) -> Path {
          Path(ellipseIn: CGRect(x: H.cx - 860 * k, y: H.cy + 120 + dy - 470 * k, width: 1720 * k, height: 940 * k))
        }
        c.fill(mat(1, 20), with: .color(Color(hex: rug.side)))
        c.fill(mat(1), with: .color(Color(hex: rug.body)))
        for i in 0..<9 { c.stroke(mat(0.94 - Double(i) * 0.03), with: .color((i % 2 == 0 ? Color.black : .white).opacity(0.1)), lineWidth: 6) }
        c.stroke(mat(0.975), with: .color(Color(hex: rug.rim).opacity(0.75)), lineWidth: 7)
      }
      var g = c
      g.translateBy(x: H.cx, y: H.cy)
      g.scaleBy(x: H.rx / 137, y: H.ry / 31)
      g.translateBy(x: -195, y: -412)
      KoaCanvas.draw(StudioPlans.stage(room), in: &g)
      // bụi trên mặt bục, vệt sạch theo đường trượt
      var dc = c
      dc.clip(to: Path(ellipseIn: CGRect(x: H.cx - H.rx + 12, y: H.cy - H.ry + 10, width: 2 * H.rx - 24, height: 2 * H.ry - 20)))
      dc.drawLayer { g in
        g.fill(Path(CGRect(x: -200, y: -200, width: 1660, height: 3136)), with: .color(col(0x8F8574, 0.5)))
        var r = SplitMix(seed: 3)
        for _ in 0..<110 {
          let x = H.cx - 560 + 1120 * r.unit(), y = H.cy - 250 + 500 * r.unit(), rx = 7 + 9 * r.unit(), ry = 4 + 4 * r.unit()
          g.fill(Path(ellipseIn: CGRect(x: x - rx, y: y - ry, width: 2 * rx, height: 2 * ry)), with: .color(col(0x9D927F, 0.7)))
        }
        g.blendMode = .destinationOut
        for j in 0...index where shots[j].dust.high != nil {
          let q = D.highPos(shots[j].dust.high!.x, shots[j].dust.high!.y)
          g.fill(Path(ellipseIn: CGRect(x: q.x - 95, y: q.y - 46, width: 190, height: 92)), with: .color(.black))
        }
      }
      // Koa: cỡ theo độ sâu, hơi nén dọc (nhìn từ trên xuống), khăn dưới chân
      let depth = (me.y - H.cy) / H.ry, w = 640 * (1 + 0.18 * depth), kk = w / 480
      c.fill(Path(ellipseIn: CGRect(x: me.x - 150 * kk, y: me.y + 6 - 40 * kk, width: 300 * kk, height: 80 * kk)), with: .color(col(0x3B2B1C, 0.2)))
      for dx in [-60.0, 60] {
        let pad = Path(ellipseIn: CGRect(x: me.x + dx * kk - 72 * kk, y: me.y + 4 - 20 * kk, width: 144 * kk, height: 40 * kk))
        c.fill(pad, with: .color(col(0xFFCF4A, 1))); c.stroke(pad, with: .color(col(0xE9AE1F, 1)), lineWidth: 3)
      }
      var o = KoaRender.Options()
      o.size = 240; o.live = true; o.t = d.t * 1000; o.build = build; o.worn = worn
      o.paper = room.light; o.flat = room.light
      o.expression = s.expression; o.mouth = s.mouth; o.gaze = s.gaze; o.walk = s.pose
      var f = c
      f.translateBy(x: me.x, y: me.y)
      f.scaleBy(x: kk * 2, y: kk * 2 * 0.9)
      f.translateBy(x: -120, y: -294)
      o.ambience = .room(room, weather: StudioTallRoom.weather(room))
      KoaCanvas.koa(o, in: &f, at: d.t)
      // loé trắng lúc cắt vào / ra
      let flash = max(1 - KoaRepairScene.seg(d.t, 18.65, 18.8), KoaRepairScene.seg(d.t, 20.63, 20.75))
      ctx.fill(Path(CGRect(origin: .zero, size: size)), with: .color(.white.opacity(0.7 * flash)))
    }
    .ignoresSafeArea()
    .allowsHitTesting(false)
    .accessibilityHidden(true)
  }

  /// Tường, kệ tạ, chậu cây và bóng nhìn từ trên.
  private func furniture(_ c: inout GraphicsContext, _ ink: RoomGround.Overhead, out: Double) {
    func col(_ hex: UInt32, _ o: Double = 1) -> Color { KoaRepairLayer.col(hex, o) }
    let wall = Path(CGRect(x: -60 - out, y: -400 - out, width: 1380 + 2 * out, height: 720 + out))
    c.fill(wall, with: .color(Color(hex: ink.wall)))
    c.fill(Path(CGRect(x: -60 - out, y: 306, width: 1380 + 2 * out, height: 16)), with: .color(Color(hex: ink.rail)))
    // kệ nhìn từ trên: mặt gỗ, hai cặp tạ
    let shelf = Path(roundedRect: CGRect(x: -40, y: 334, width: 400, height: 200), cornerRadius: 10)
    c.fill(shelf.offsetBy(dx: 10, dy: 22), with: .color(.black.opacity(0.28)))
    c.fill(shelf, with: .color(Color(hex: ink.shelf))); c.stroke(shelf, with: .color(Color(hex: ink.shelfEdge)), lineWidth: 6)
    for x: Double in [50, 220] {
      c.fill(Path(roundedRect: CGRect(x: x - 40, y: 428, width: 80, height: 12), cornerRadius: 6), with: .color(Color(hex: ink.ball)))
      for dx: Double in [-52, 52] {
        c.fill(Path(roundedRect: CGRect(x: x + dx - 15, y: 404, width: 30, height: 60), cornerRadius: 9), with: .color(col(0x24242A)))
        c.fill(Path(roundedRect: CGRect(x: x + dx * 1.42 - 6, y: 412, width: 12, height: 44), cornerRadius: 5), with: .color(Color(hex: ink.accent)))
      }
    }
    c.fill(Path(ellipseIn: CGRect(x: 1060, y: 520, width: 190, height: 170)), with: .color(.black.opacity(0.25)))
    c.fill(KoaRepairLayer.circle(CGPoint(x: 1130, y: 600), 62), with: .color(col(0xE8D9C4)))
    for a in stride(from: 0.0, to: 360, by: 40) {
      var g = c
      g.translateBy(x: 1130, y: 600); g.rotate(by: .degrees(a))
      g.fill(Path(ellipseIn: CGRect(x: -20, y: -152, width: 40, height: 150)), with: .color(col(Int(a) % 80 == 0 ? 0x3E8A54 : 0x2F7045)))
    }
    let ball = CGPoint(x: 1230, y: 830)
    c.fill(KoaRepairLayer.circle(CGPoint(x: ball.x + 8, y: ball.y + 18), 92), with: .color(.black.opacity(0.25)))
    c.fill(KoaRepairLayer.circle(ball, 90), with: .color(Color(hex: ink.ball)))
    for r: Double in [30, 60] { c.stroke(KoaRepairLayer.circle(ball, r), with: .color(.white.opacity(0.22)), lineWidth: 4) }
  }

  /// Mặt sàn đúng vật liệu đang dùng: ván dài, xương cá, tấm cao su hay bê tông. Cột toả ra phía người xem.
  private func floor(_ c: inout GraphicsContext, _ ink: RoomGround.Overhead, out: Double) {
    func at(_ u: Double, _ y: Double) -> CGPoint { CGPoint(x: 640 + u * (70 + 190 * (y + 200) / 3136), y: y) }
    let kind = RoomGround.floor(room), seam = Color(hex: ink.seam), n = out > 0 ? 24 : 9
    c.fill(Path(CGRect(x: -400 - out, y: -400, width: 2060 + 2 * out, height: 3536)), with: .color(Color(hex: ink.floor)))
    var pale = Path(), lines = Path()
    // hàng ngang thưa dần về phía người xem
    var rows = [320.0]
    while rows.last! < 2936 { rows.append(rows.last! + (kind == .herringbone ? 60 : 190) * (0.75 + rows.last! / 2600)) }
    for i in -n..<n {
      let u = Double(i)
      switch kind {
      case .herringbone:
        let up = i.isMultiple(of: 2)
        for (j, y) in rows.enumerated() where j + 1 < rows.count {
          let h = rows[j + 1] - y, a = up ? 2 * h : 0, b = up ? 0 : 2 * h
          if (j + i + 48) % 3 == 0 {
            pale.addLines([at(u, y + a), at(u + 1, y + b), at(u + 1, y + b + h), at(u, y + a + h)]); pale.closeSubpath()
          }
          lines.move(to: at(u, y + a)); lines.addLine(to: at(u + 1, y + b))
        }
        lines.move(to: at(u, 300)); lines.addLine(to: at(u, 2936))
      case .smoke, .timber:
        if (i + 48) % 3 == 0 { pale.addLines([at(u, 300), at(u + 1, 300), at(u + 1, 2936), at(u, 2936)]); pale.closeSubpath() }
        lines.move(to: at(u, 300)); lines.addLine(to: at(u, 2936))
        for (j, y) in rows.enumerated() where (j + i * 2 + 96) % 4 == 0 { lines.move(to: at(u, y)); lines.addLine(to: at(u + 1, y)) }
      case .rubber, .concrete, .paver:
        // tấm vuông lớn: hai cột một tấm
        guard i.isMultiple(of: 2) else { continue }
        lines.move(to: at(u, 300)); lines.addLine(to: at(u, 2936))
        for (j, y) in rows.enumerated() where j.isMultiple(of: 2) {
          lines.move(to: at(u, y)); lines.addLine(to: at(u + 2, y))
          if (j / 2 + i / 2 + 48) % 3 == 0, j + 2 < rows.count {
            pale.addLines([at(u, y), at(u + 2, y), at(u + 2, rows[j + 2]), at(u, rows[j + 2])]); pale.closeSubpath()
          }
        }
      }
    }
    c.fill(pale, with: .color(Color(hex: ink.pale).opacity(0.35)))
    c.stroke(lines, with: .color(seam.opacity(0.7)), lineWidth: 5)
  }
}
