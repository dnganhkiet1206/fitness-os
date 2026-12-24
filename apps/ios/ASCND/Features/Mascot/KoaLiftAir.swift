import ASCNDCore
import SwiftUI

/// The air around a lift: a breath out at the top of the hard reps, and a little chalk dust when the plates meet the
/// podium. Soft shapes only, no lines, stars or sparks.
///
/// Hơi thở và bụi nhẹ lúc Koa tập (Kiệt 24/12): phòng gym sạch, không phải trò chơi.
enum KoaLiftAir {
  /// `unit`: một đơn vị của khung hình 240 × 300; `top`: phần trống phía trên đầu.
  static func draw(_ f: KoaLift.Frame, in c: GraphicsContext, canvas: CGSize, top: CGFloat, unit u: Double, light: Bool) {
    func point(_ x: Double, _ y: Double) -> CGPoint { CGPoint(x: canvas.width / 2 + (x - 120) * u, y: top + y * u) }
    func puff(_ x: Double, _ y: Double, _ r: Double, _ alpha: Double, _ tone: Color) {
      let p = point(x, y), size = r * u
      c.fill(
        Path(ellipseIn: CGRect(x: p.x - size, y: p.y - size * 0.72, width: size * 2, height: size * 1.44)),
        with: .radialGradient(
          Gradient(colors: [tone.opacity(alpha), tone.opacity(alpha * 0.55), tone.opacity(0)]), center: p, startRadius: 0, endRadius: size))
    }
    if let b = f.breath {
      // ra khỏi miệng, toả sang hai bên và chìm xuống, tan dần
      let fade = sin(.pi * min(1, b * 1.05)), go = 1 - pow(1 - b, 2)
      let tone = light ? Color(red: 0.62, green: 0.68, blue: 0.75) : .white
      for side in [-1.0, 1.0] {
        puff(120 + side * (10 + 30 * go), 137 + f.drop + 9 * go, 7 + 11 * go, 0.42 * fade, tone)
        puff(120 + side * (6 + 17 * go), 139 + f.drop + 13 * go, 5 + 7 * go, 0.3 * fade, tone)
      }
    }
    if let since = f.landed {
      let k = min(1, since / 0.6), go = 1 - pow(1 - k, 3), fade = pow(1 - k, 1.4)
      let tone = light ? Color(red: 0.72, green: 0.66, blue: 0.58) : Color(red: 0.86, green: 0.83, blue: 0.78)
      for side in [-1.0, 1.0] {
        let x = 120 + side * 163
        for (d, r) in [(-1.0, 13.0), (1.0, 13.0)] {
          puff(x + d * (7 + 13 * go), 294 - 5 * go, r * (0.5 + 0.8 * go), 0.5 * fade, tone)
        }
      }
    }
  }
}
