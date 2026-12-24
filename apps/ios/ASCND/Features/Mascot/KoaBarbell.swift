import ASCNDCore
import ASCNDDesignSystem
import SwiftUI

/// A loaded barbell seen from the front, for Koa's `.rack` pose. Draw it behind Koa with its middle at `hand`.
///
/// Đòn tạ nhìn thẳng: thanh thép võng dưới sức nặng, mỗi bên hai bánh lớn, một bánh nhỏ và khoá.
struct KoaBarbell: View {
  let plate: CGFloat
  /// Hai đầu tụt xuống bao nhiêu điểm so với chỗ tay nắm.
  let sag: CGFloat

  /// Tâm bàn tay của dáng `.rack` trong khung 240 × 300 của hình Koa.
  static let hand = grip(.rack)
  /// Tâm bàn tay của dáng `.pull` (kéo tạ từ sàn).
  static let low = grip(.pull)

  private static func grip(_ g: KoaGesture) -> (x: Double, y: Double) {
    var o = KoaRender.Options()
    o.gesture = g
    o.live = false
    o.build = 4
    let p = KoaRender.paws(o).right ?? (208, 164)
    return (p.x, g == .rack ? p.y + 7 : p.y - 8)
  }

  var body: some View {
    Canvas { c, size in Self.draw(c, size: size, plate: plate, sag: sag) }
  }

  /// Vẽ đòn tạ vào giữa khung `size`, để hình Koa đặt được nó giữa thân và hai bàn tay.
  static func draw(_ c: GraphicsContext, size: CGSize, plate: CGFloat, sag: CGFloat) {
    let w = size.width, y = size.height / 2, t = max(3, plate * 0.05)
    var rod = Path()
    rod.move(to: CGPoint(x: plate * 0.05, y: y + sag))
    rod.addQuadCurve(to: CGPoint(x: w - plate * 0.05, y: y + sag), control: CGPoint(x: w / 2, y: y - sag * 1.6))
    c.stroke(rod, with: .color(Color(white: 0.34)), style: StrokeStyle(lineWidth: t, lineCap: .round))
    var shine = c
    shine.translateBy(x: 0, y: -t * 0.22)
    shine.stroke(rod, with: .color(Color(white: 0.82)), style: StrokeStyle(lineWidth: t * 0.4, lineCap: .round))
    for side in [0, 1] {
      var h = c
      if side == 1 {
        h.translateBy(x: w, y: 0)
        h.scaleBy(x: -1, y: 1)
      }
      h.translateBy(x: 0, y: y + sag)
      h.rotate(by: .radians(-Double(sag / w) * 3))
      let d = plate * 0.13
      steel(h, x: 0, width: d * 0.8, height: plate * 0.12)
      disc(h, x: d * 0.85, width: d * 0.85, height: plate * 0.62, colour: Color(white: 0.2))
      disc(h, x: d * 1.85, width: d, height: plate * 0.98, colour: Color(white: 0.13))
      disc(h, x: d * 3.0, width: d, height: plate * 0.98, colour: Color(red: 0.62, green: 0.17, blue: 0.1))
      steel(h, x: d * 4.1, width: d * 0.4, height: plate * 0.18)
    }
  }

  private static func steel(_ c: GraphicsContext, x: CGFloat, width: CGFloat, height: CGFloat) {
    let r = CGRect(x: x, y: -height / 2, width: width, height: height)
    c.fill(
      Path(roundedRect: r, cornerRadius: width * 0.25),
      with: .linearGradient(
        Gradient(colors: [Color(white: 0.86), Color(white: 0.5), Color(white: 0.3)]),
        startPoint: CGPoint(x: 0, y: r.minY), endPoint: CGPoint(x: 0, y: r.maxY)))
  }

  private static func disc(_ c: GraphicsContext, x: CGFloat, width: CGFloat, height: CGFloat, colour: Color) {
    let r = CGRect(x: x, y: -height / 2, width: width, height: height), p = Path(roundedRect: r, cornerRadius: width * 0.32)
    c.fill(
      p, with: .linearGradient(
        Gradient(colors: [colour.mix(with: .white, by: 0.22), colour, colour.mix(with: .black, by: 0.5)]),
        startPoint: CGPoint(x: 0, y: r.minY), endPoint: CGPoint(x: 0, y: r.maxY)))
    c.stroke(p, with: .color(.white.opacity(0.16)), lineWidth: 0.75)
  }
}
