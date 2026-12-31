import ASCNDCore
import ASCNDDesignSystem
import SwiftUI

/// Ánh sáng của phòng Koa ở một tầng (`RoomLight`): lớp tối có khoét lỗ ở mọi nguồn sáng, rồi quầng sáng cộng thêm vào.
/// Đứng yên nên chỉ vẽ một lần; lửa bập bùng và neon chập chờn đã có lớp động riêng.
struct KoaRoomLight: View, Equatable {
  let light: RoomLight
  let depth: RoomLight.Depth
  let k: Double
  var drop = 0.0
  var side = 0.0

  var body: some View {
    ZStack {
      if depth != .far {
        Canvas { ctx, size in shade(ctx, size) }
      }
      Canvas { ctx, _ in bloom(ctx) }
        .blendMode(.plusLighter)
    }
    .allowsHitTesting(false)
    .accessibilityHidden(true)
  }

  private func room(_ ctx: GraphicsContext) -> GraphicsContext {
    var c = ctx
    c.translateBy(x: side, y: drop)
    c.scaleBy(x: k, y: k)
    return c
  }

  private func soft(_ c: GraphicsContext, _ x: Double, _ y: Double, _ rx: Double, _ ry: Double, _ tint: Color, _ alpha: Double) {
    guard alpha > 0 else { return }
    var g = c
    g.translateBy(x: x, y: y)
    g.scaleBy(x: rx, y: ry)
    // bốn mốc theo đường cong mềm: hai mốc thì lộ mép hình bầu dục
    let stops = [(0.0, 1.0), (0.3, 0.78), (0.6, 0.34), (0.82, 0.09), (1, 0)].map { Gradient.Stop(color: tint.opacity(alpha * $0.1), location: $0.0) }
    g.fill(Path(ellipseIn: CGRect(x: -1, y: -1, width: 2, height: 2)), with: .radialGradient(Gradient(stops: stops), center: .zero, startRadius: 0, endRadius: 1))
  }

  private func shade(_ ctx: GraphicsContext, _ size: CGSize) {
    let ink = Color(hex: light.shade)
    var c = room(ctx)
    if depth == .near {
      for h in light.hollows { soft(c, h.x, h.y, h.rx, h.ry, ink, h.alpha) }
    } else {
      let top = -drop / k, height = size.height / k, foot = top + height
      func at(_ y: Double) -> Double { min(1, max(0, (y - top) / height)) }
      c.fill(
        Path(CGRect(x: -side / k - 2, y: top - 2, width: size.width / k + 4, height: height + 4)),
        with: .linearGradient(
          Gradient(stops: [
            .init(color: ink.opacity(light.ceiling), location: 0), .init(color: ink.opacity(light.body), location: at(120)),
            .init(color: ink.opacity(light.body), location: at(470)), .init(color: ink.opacity(light.front), location: 1),
          ]), startPoint: CGPoint(x: 0, y: top), endPoint: CGPoint(x: 0, y: foot)))
    }
    c.blendMode = .destinationOut
    for p in light.pools[depth == .near ? .near : .middle] ?? [] where p.opens > 0 { soft(c, p.x, p.y, p.rx, p.ry, .black, p.opens) }
  }

  private func bloom(_ ctx: GraphicsContext) {
    let c = room(ctx)
    if depth == .middle {
      for s in light.shafts {
        var b = c
        b.addFilter(.blur(radius: 9 * k))
        let p = Path { p in
          p.move(to: CGPoint(x: s.topX, y: s.topY))
          p.addLine(to: CGPoint(x: s.topEnd, y: s.topY))
          p.addLine(to: CGPoint(x: s.footEnd, y: s.footY))
          p.addLine(to: CGPoint(x: s.footX, y: s.footY))
          p.closeSubpath()
        }
        let tint = Color(hex: s.colour)
        b.fill(
          p, with: .linearGradient(
            Gradient(colors: [tint.opacity(s.alpha), tint.opacity(s.alpha * 0.55), tint.opacity(0)]),
            startPoint: CGPoint(x: (s.topX + s.topEnd) / 2, y: s.topY), endPoint: CGPoint(x: (s.footX + s.footEnd) / 2, y: s.footY)))
      }
    }
    for p in light.pools[depth] ?? [] { soft(c, p.x, p.y, p.rx, p.ry, Color(hex: p.colour), p.bloom) }
  }
}
