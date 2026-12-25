import ASCNDCore
import SwiftUI

/// Phần sống của thành phố ngoài cửa sổ phòng (Kiệt 24/12/2026: "thành phố phía sau koa chưa đủ sinh động"): xe hai chiều trên
/// cầu, tàu và thuyền buồm qua sông kèm vệt nước, mặt nước lấp lánh, thang máy kính chạy trong tháp, đèn báo thở trên đỉnh,
/// đàn chim ban ngày, máy bay ban đêm. Toạ độ phòng, cắt theo vòm cửa. Mọi thứ nhỏ và chậm để Koa vẫn là tâm điểm.
enum WindowCityLive {
  private static func h(_ i: Int, _ k: Double) -> Double { let v = sin(Double(i) * 127.1 + k * 311.7) * 43758.5453; return v - v.rounded(.down) }
  private static func rgb(_ r: Double, _ g: Double, _ b: Double, _ a: Double = 1) -> Color { StudioWeather.rgb(r, g, b, a) }

  static func draw(_ c: inout GraphicsContext, t: Double, variant: Int, night: Bool, weather: KoaWeather, lit: Color) {
    let arch = StudioTall.arch
    c.clip(to: StudioWeather.archPath().offsetBy(dx: arch.x, dy: arch.y))
    let life = StudioTall.cityLife(variant: variant), left = 196.0, span = 182.0
    let rough = weather == .rain || weather == .snow

    // từng ô đèn tắt bật theo nhịp riêng, không đồng loạt
    if night {
      for (i, w) in life.windows.enumerated() where sin(t * (0.21 + 0.05 * Double(i % 7)) + Double(i) * 1.9) > -0.1 {
        c.fill(Path(CGRect(x: w.x, y: w.y, width: w.w, height: w.h)), with: .color(lit))
      }
    }
    // thang máy kính: lên, dừng, rồi xuống
    if let lift = life.lift {
      let u = (t / 19).truncatingRemainder(dividingBy: 1), s = min(1, max(0, u < 0.5 ? (u - 0.04) / 0.4 : (0.94 - u) / 0.4))
      let y = lift.bottom + (lift.top - lift.bottom) * s * s * (3 - 2 * s)
      if night { c.fill(Path(ellipseIn: CGRect(x: lift.x - 4, y: y - 4, width: 8, height: 8)), with: .color(rgb(255, 226, 170, 0.22))) }
      c.fill(Path(roundedRect: CGRect(x: lift.x - 1.2, y: y - 2, width: 2.4, height: 4), cornerRadius: 0.8), with: .color(night ? rgb(255, 240, 208) : rgb(255, 255, 255)))
    }
    // đèn báo trên đỉnh, sáng dần rồi tắt dần
    for (i, b) in life.beacons.enumerated() {
      let a = pow(0.5 + 0.5 * sin(t * 1.7 + Double(i) * 1.3), 3)
      if night { c.fill(Path(ellipseIn: CGRect(x: b.x - 4, y: b.y - 4, width: 8, height: 8)), with: .color(rgb(255, 90, 70, 0.32 * a))) }
      c.fill(Path(ellipseIn: CGRect(x: b.x - 1.4, y: b.y - 1.4, width: 2.8, height: 2.8)), with: .color(rgb(255, 106, 85, 0.25 + 0.75 * a)))
    }

    // mặt nước: vệt sáng dài ra rồi tan
    for i in 0..<20 {
      let a = sin(t * (0.7 + 0.8 * h(i, 1)) + h(i, 2) * 6.28)
      guard a > 0 else { continue }
      let w = (3 + 9 * h(i, 3)) * (0.5 + 0.5 * a), x = left + span * h(i, 4) + 2 * sin(t * 0.3 + Double(i))
      c.fill(Path(CGRect(x: x - w / 2, y: 126 + 11 * h(i, 5), width: w, height: 0.9)), with: .color(night ? rgb(255, 208, 140, 0.75 * a) : rgb(255, 255, 255, 0.9 * a)))
    }
    // tàu khách đi sang phải, thuyền buồm đi ngược lại
    let ferry = StudioWeather.wrap(t * 3.4 + 60 + 71 * Double(variant), span + 70) - 35 + left
    boat(&c, x: ferry, y: 131.5 + 0.3 * sin(t * 1.3), night: night)
    if !rough {
      let sail = left + span + 20 - StudioWeather.wrap(t * 1.7 + 95 + 40 * Double(variant), span + 90)
      yacht(&c, x: sail, y: 136 + 0.3 * sin(t * 1.1 + 2), tilt: 0.04 * sin(t * 0.8), night: night)
    }
    cars(&c, t: t, left: left, span: span, night: night, seed: variant * 40)
    if night { if !rough { plane(&c, t: t + 31 * Double(variant)) } } else if !rough { birds(&c, t: t + 17 * Double(variant)) }
  }

  /// Hai làn trên cầu; mỗi làn một tốc độ chung cộng chút chênh nên xe dồn rồi giãn mà không đâm nhau rõ.
  private static func cars(_ c: inout GraphicsContext, t: Double, left: Double, span: Double, night: Bool, seed: Int) {
    let paint = [rgb(226, 92, 74), rgb(250, 250, 250), rgb(58, 74, 98), rgb(240, 178, 62), rgb(86, 138, 184)]
    for i in 0..<12 {
      let away = i % 2 == 0, lane = Double(i / 2) / 6
      let speed = (away ? 8.5 : 7) + 0.9 * sin(t * 0.13 + Double(i))
      let road = span + 30, s = StudioWeather.wrap(t * (away ? 8.5 : 7) + speed + lane * road + 14 * h(seed + i, 7), road)
      let x = away ? left - 15 + s : left + span + 15 - s, y = away ? 118.2 : 117.2, bus = i % 7 == 3, w = bus ? 7.5 : 4.2, tall = bus ? 2.8 : 1.5
      var body = Path(roundedRect: CGRect(x: x - w / 2, y: y - tall, width: w, height: tall), cornerRadius: 0.7)
      if !bus { body.addPath(Path(roundedRect: CGRect(x: x - 1.2, y: y - 2.5, width: 2.5, height: 1.6), cornerRadius: 0.6)) }
      c.fill(body, with: .color(night ? rgb(38, 36, 62) : bus ? rgb(255, 122, 69) : paint[(i + seed) % 5]))
      guard night else { continue }
      let front = x + (away ? w / 2 : -w / 2), back = x - (away ? w / 2 : -w / 2), beam = away ? 6.0 : -6.0
      c.fill(Path { p in p.move(to: CGPoint(x: front, y: y - 1)); p.addLine(to: CGPoint(x: front + beam, y: y - 1.8)); p.addLine(to: CGPoint(x: front + beam, y: y + 0.4)); p.closeSubpath() }, with: .color(rgb(255, 236, 190, 0.35)))
      c.fill(Path(ellipseIn: CGRect(x: front - 0.8, y: y - 1.7, width: 1.6, height: 1.4)), with: .color(rgb(255, 244, 214)))
      c.fill(Path(ellipseIn: CGRect(x: back - 0.7, y: y - 1.6, width: 1.4, height: 1.2)), with: .color(rgb(240, 78, 66)))
      if bus { c.fill(Path(CGRect(x: x - 2.8, y: y - 2.3, width: 5.6, height: 0.9)), with: .color(rgb(255, 220, 160))) }
    }
  }

  private static func wake(_ c: inout GraphicsContext, from x: Double, y: Double, length: Double, dir: Double, night: Bool) {
    for (dy, a) in [(0.0, 0.8), (1.5, 0.45)] {
      c.stroke(
        Path { p in p.move(to: CGPoint(x: x, y: y + dy)); p.addLine(to: CGPoint(x: x - dir * length, y: y + dy * 1.6)) },
        with: .linearGradient(Gradient(colors: [.white.opacity(night ? a * 0.5 : a), .white.opacity(0)]), startPoint: CGPoint(x: x, y: y), endPoint: CGPoint(x: x - dir * length, y: y)), lineWidth: 0.7)
    }
  }

  private static func boat(_ c: inout GraphicsContext, x: Double, y: Double, night: Bool) {
    wake(&c, from: x - 9, y: y + 0.4, length: 24, dir: 1, night: night)
    c.fill(Path(roundedRect: CGRect(x: x - 7, y: y - 4.6, width: 12, height: 3.4), cornerRadius: 0.8), with: .color(night ? rgb(122, 112, 146) : .white))
    c.fill(Path(roundedRect: CGRect(x: x - 3, y: y - 6.8, width: 6, height: 2.6), cornerRadius: 0.7), with: .color(night ? rgb(98, 90, 128) : rgb(236, 241, 245)))
    c.fill(Path { p in p.move(to: CGPoint(x: x - 9.5, y: y - 1.8)); p.addLine(to: CGPoint(x: x + 10.5, y: y - 1.8)); p.addLine(to: CGPoint(x: x + 7.5, y: y + 1)); p.addLine(to: CGPoint(x: x - 8.5, y: y + 1)); p.closeSubpath() },
      with: .color(night ? rgb(34, 40, 74) : rgb(44, 92, 138)))
    c.fill(Path(CGRect(x: x - 9.3, y: y - 1.8, width: 19.4, height: 0.7)), with: .color(night ? rgb(170, 96, 84) : rgb(255, 122, 69)))
    for i in 0..<5 { c.fill(Path(CGRect(x: x - 6 + Double(i) * 2.2, y: y - 3.8, width: 1.4, height: 1.3)), with: .color(night ? rgb(255, 220, 156) : rgb(108, 152, 186))) }
    if night { for i in 0..<4 { c.fill(Path(CGRect(x: x - 5 + Double(i) * 2.8, y: y + 2.2, width: 1.6, height: 0.7)), with: .color(rgb(255, 214, 150, 0.6))) } }
  }

  private static func yacht(_ c: inout GraphicsContext, x: Double, y: Double, tilt: Double, night: Bool) {
    wake(&c, from: x + 4, y: y + 0.4, length: 13, dir: -1, night: night)
    var b = c
    b.translateBy(x: x, y: y); b.rotate(by: .radians(tilt))
    b.fill(Path { p in p.move(to: CGPoint(x: 0.4, y: -12)); p.addQuadCurve(to: CGPoint(x: 4.8, y: -1.8), control: CGPoint(x: 4.2, y: -6)); p.addLine(to: CGPoint(x: 0.4, y: -1.8)); p.closeSubpath() }, with: .color(night ? rgb(196, 184, 210) : .white))
    b.fill(Path { p in p.move(to: CGPoint(x: -0.4, y: -10.5)); p.addLine(to: CGPoint(x: -4, y: -1.8)); p.addLine(to: CGPoint(x: -0.4, y: -1.8)); p.closeSubpath() }, with: .color(night ? rgb(176, 108, 100) : rgb(255, 138, 92)))
    b.fill(Path { p in p.move(to: CGPoint(x: -5.4, y: -1.1)); p.addLine(to: CGPoint(x: 5, y: -1.1)); p.addLine(to: CGPoint(x: 3.6, y: 0.9)); p.addLine(to: CGPoint(x: -3.8, y: 0.9)); p.closeSubpath() }, with: .color(night ? rgb(64, 56, 88) : rgb(122, 82, 58)))
    if night { b.fill(Path(ellipseIn: CGRect(x: -0.8, y: -13, width: 1.6, height: 1.6)), with: .color(rgb(255, 240, 208))) }
  }

  /// Đàn chim bay ngang rồi vắng một lúc; vỗ vài nhịp rồi lượn.
  private static func birds(_ c: inout GraphicsContext, t: Double) {
    let u = t.truncatingRemainder(dividingBy: 34) / 22
    guard u < 1 else { return }
    for (i, p) in [(0.0, 0.0), (-9, 5), (-10, -5), (-19, 9), (-20, -8), (-29, 3)].enumerated() {
      let x = 190 + 230 * u + p.0 + 1.5 * sin(t * 0.7 + Double(i)), y = 26 - 34 * u + p.1 + 5 * sin(u * 7)
      let flap = sin(t * 9 + Double(i) * 0.9) * (sin(t * 0.9 + Double(i) * 0.4) > -0.3 ? 1 : 0.15), s = i == 0 ? 3.4 : 2.9
      c.stroke(
        Path { q in
          q.move(to: CGPoint(x: x - s, y: y - flap * 1.7)); q.addQuadCurve(to: CGPoint(x: x, y: y), control: CGPoint(x: x - s * 0.45, y: y - 1.1 - flap * 0.8))
          q.addQuadCurve(to: CGPoint(x: x + s, y: y - flap * 1.7), control: CGPoint(x: x + s * 0.45, y: y - 1.1 - flap * 0.8))
        }, with: .color(rgb(62, 84, 110)), style: StrokeStyle(lineWidth: 1, lineCap: .round))
    }
  }

  private static func plane(_ c: inout GraphicsContext, t: Double) {
    let u = t.truncatingRemainder(dividingBy: 52) / 30
    guard u < 1 else { return }
    let x = 384 - 190 * u, y = -52 - 42 * u
    c.fill(Path(ellipseIn: CGRect(x: x - 0.9, y: y - 0.9, width: 1.8, height: 1.8)), with: .color(.white.opacity(0.9)))
    if sin(t * 5) > 0.5 { c.fill(Path(ellipseIn: CGRect(x: x + 1.4, y: y - 0.6, width: 2, height: 2)), with: .color(rgb(255, 92, 84))) }
  }
}
