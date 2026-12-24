import ASCNDCore
import ASCNDDesignSystem
import SwiftUI

/// What shares the podium with Koa during a scene: the rope, the exercise ball, the small visitor, the dust of a landing.
/// Drawn in two passes, behind and in front of Koa, in the same units as `KoaPlay`.
///
/// Đồ của cảnh diễn (`KoaPlay`), vẽ hai lượt: sau Koa và trước Koa. Phòng và tấm storyboard dùng chung lớp này.
struct KoaPlayProps: View {
  let frame: KoaPlay.Frame
  let front: Bool
  /// Chỗ đứng của Koa (mặt sàn) trong khung vẽ, và điểm trên một đơn vị hình.
  let foot: CGPoint
  let unit: Double
  let light: Bool
  /// Phòng đang dùng, để bóng của cảnh đúng là quả bóng của phòng.
  let room: StudioScene.Options

  var body: some View {
    Canvas { ctx, _ in
      var c = ctx
      c.translateBy(x: foot.x, y: foot.y)
      c.scaleBy(x: unit, y: unit)
      if front { dust(in: c) } else { whirl(in: c) }
      switch frame.prop {
      case .none: break
      case .rope(let turn, let speed, let alpha): rope(turn, speed, alpha, in: c)
      case .ball(let x, let y, let r, let roll, let press): if !front { ball(x, y, r, roll, press, in: c) }
      case .visitor(let kind, let x, let y, let beat, let heading, let alpha):
        if front { visitor(kind, x, y, beat, heading, alpha, in: c) }
      }
    }
    .allowsHitTesting(false)
    .accessibilityHidden(true)
  }

  // MARK: Dây nhảy

  private func rope(_ turn: Double, _ speed: Double, _ alpha: Double, in ctx: GraphicsContext) {
    guard let l = frame.hand(left: true), let r = frame.hand(left: false) else { return }
    var c = ctx
    c.opacity = alpha
    let cord = Color(red: 0.95, green: 0.40, blue: 0.22), deep = Color(red: 0.66, green: 0.22, blue: 0.10)
    func curve(_ turn: Double) -> Path {
      let k = cos(turn * 2 * .pi), hand = (l.y + r.y) / 2
      // dài gần như không đổi: hạ xuống thì xoè ngang, lên trên đầu thì vươn cao
      let top = 338 + frame.air, bottom = 3.0
      let mid = (top + bottom) / 2 - k * (top - bottom) / 2, half = 108 + 16 * k + 14 * (1 - abs(k))
      let pull = (mid - 0.25 * hand) / 0.75
      var p = Path()
      p.move(to: CGPoint(x: l.x, y: -l.y))
      p.addCurve(to: CGPoint(x: r.x, y: -r.y), control1: CGPoint(x: -half * 1.28, y: -pull), control2: CGPoint(x: half * 1.28, y: -pull))
      return p
    }
    func inFront(_ t: Double) -> Bool { t - t.rounded(.down) > 0.5 }
    if speed > 0.6 {
      // vệt mờ của dây đang quay
      for i in 1...6 {
        let t = turn - 0.017 * Double(i) * min(2.2, speed)
        guard inFront(t) == front else { continue }
        c.stroke(curve(t), with: .color(cord.opacity(0.26 * (1 - Double(i) / 7))), style: StrokeStyle(lineWidth: 3.6, lineCap: .round))
      }
    }
    if inFront(turn) == front {
      let p = curve(turn)
      c.stroke(p, with: .color(deep), style: StrokeStyle(lineWidth: 5, lineCap: .round))
      c.stroke(p, with: .color(cord), style: StrokeStyle(lineWidth: 3.4, lineCap: .round))
    }
    guard !front else { return }
    for (h, s) in [(l, -1.0), (r, 1.0)] {
      var g = c
      g.translateBy(x: h.x, y: -h.y)
      g.rotate(by: .degrees(s * 14))
      g.fill(Path(roundedRect: CGRect(x: -20, y: -4.6, width: 40, height: 9.2), cornerRadius: 4.6), with: .color(Color(white: light ? 0.2 : 0.3)))
      g.fill(Path(roundedRect: CGRect(x: s > 0 ? 13 : -20, y: -4.6, width: 7, height: 9.2), cornerRadius: 3), with: .color(cord))
    }
  }

  // MARK: Bóng

  private func ball(_ x: Double, _ y: Double, _ r: Double, _ roll: Double, _ press: Double, in ctx: GraphicsContext) {
    // bóng đổ: mờ và nhỏ dần khi bóng rời sàn
    let gap = max(0, y - r), near = max(0, 1 - gap / 90)
    ctx.fill(
      Path(ellipseIn: CGRect(x: x - r * 1.05, y: -5, width: r * 2.1, height: 13)),
      with: .radialGradient(
        Gradient(colors: [.black.opacity((light ? 0.3 : 0.5) * near), .black.opacity(0)]), center: CGPoint(x: x, y: 1), startRadius: 0, endRadius: r * 1.05))
    let art = KoaPlayBall.of(room)
    var c = ctx
    c.translateBy(x: x, y: -(y - r))
    c.scaleBy(x: 1 + 0.07 * press, y: 1 - 0.09 * press)
    c.translateBy(x: 0, y: -r)
    c.scaleBy(x: r / art.r, y: r / art.r)
    var fill = c
    fill.translateBy(x: -art.x, y: -art.y)
    KoaCanvas.draw(art.skin, in: &fill)
    c.clip(to: Path(ellipseIn: CGRect(x: -art.r, y: -art.r, width: 2 * art.r, height: 2 * art.r)))
    c.rotate(by: .degrees(roll))
    c.translateBy(x: -art.x, y: -art.y)
    KoaCanvas.draw(art.seams, in: &c)
  }

  // MARK: Vị khách

  private func visitor(_ kind: KoaPlay.Visitor, _ x: Double, _ y: Double, _ beat: Double, _ heading: Double, _ alpha: Double, in ctx: GraphicsContext) {
    var c = ctx
    c.opacity = alpha
    c.translateBy(x: x, y: -y)
    switch kind {
    case .firefly:
      let glow = 0.55 + 0.45 * beat
      for (r, a) in [(26.0, 0.32), (12.0, 0.6)] {
        c.fill(
          Path(ellipseIn: CGRect(x: -r, y: -r, width: 2 * r, height: 2 * r)),
          with: .radialGradient(
            Gradient(colors: [Color(red: 1, green: 0.88, blue: 0.45).opacity(a * glow), Color(red: 1, green: 0.8, blue: 0.35).opacity(0)]),
            center: .zero, startRadius: 0, endRadius: r))
      }
      c.rotate(by: .degrees(heading))
      for s in [-1.0, 1.0] {
        var w = c
        w.rotate(by: .degrees(s * (28 + 34 * beat)))
        w.fill(Path(ellipseIn: CGRect(x: -2.6, y: -12, width: 5.2, height: 11)), with: .color(.white.opacity(0.5)))
      }
      c.fill(Path(ellipseIn: CGRect(x: -2.9, y: -6, width: 5.8, height: 8)), with: .color(Color(red: 0.24, green: 0.18, blue: 0.16)))
      c.fill(Path(ellipseIn: CGRect(x: -3.1, y: 0, width: 6.2, height: 7)), with: .color(Color(red: 1, green: 0.93, blue: 0.6)))
    case .butterfly:
      c.scaleBy(x: 1.3, y: 1.3)
      c.rotate(by: .degrees(heading * 0.7))
      let open = 0.28 + 0.72 * beat
      for s in [-1.0, 1.0] {
        var w = c
        w.scaleBy(x: s * open, y: 1)
        var upper = Path()
        upper.move(to: CGPoint(x: 0.5, y: -2))
        upper.addCurve(to: CGPoint(x: 19, y: -17), control1: CGPoint(x: 4, y: -15), control2: CGPoint(x: 13, y: -21))
        upper.addCurve(to: CGPoint(x: 0.5, y: 1), control1: CGPoint(x: 24, y: -9), control2: CGPoint(x: 12, y: 1))
        var lower = Path()
        lower.move(to: CGPoint(x: 0.5, y: 0))
        lower.addCurve(to: CGPoint(x: 12, y: 13), control1: CGPoint(x: 11, y: -1), control2: CGPoint(x: 17, y: 6))
        lower.addCurve(to: CGPoint(x: 0.5, y: 4), control1: CGPoint(x: 8, y: 17), control2: CGPoint(x: 2, y: 12))
        w.fill(lower, with: .color(Color(red: 0.93, green: 0.45, blue: 0.2)))
        w.fill(
          upper,
          with: .linearGradient(
            Gradient(colors: [Color(red: 1, green: 0.72, blue: 0.32), Color(red: 0.93, green: 0.42, blue: 0.18)]), startPoint: .zero, endPoint: CGPoint(x: 20, y: -16)))
        w.stroke(upper, with: .color(Color(red: 0.3, green: 0.17, blue: 0.13)), lineWidth: 1.5)
        w.stroke(lower, with: .color(Color(red: 0.3, green: 0.17, blue: 0.13)), lineWidth: 1.2)
        w.fill(Path(ellipseIn: CGRect(x: 14, y: -15, width: 3, height: 3)), with: .color(.white.opacity(0.9)))
        w.fill(Path(ellipseIn: CGRect(x: 8, y: 7.5, width: 2.4, height: 2.4)), with: .color(.white.opacity(0.8)))
        var feeler = Path()
        feeler.move(to: CGPoint(x: 0, y: -6))
        feeler.addQuadCurve(to: CGPoint(x: 5, y: -14), control: CGPoint(x: 1, y: -11))
        c.stroke(feeler.applying(CGAffineTransform(scaleX: s, y: 1)), with: .color(Color(red: 0.3, green: 0.17, blue: 0.13)), style: StrokeStyle(lineWidth: 1, lineCap: .round))
      }
      c.fill(Path(roundedRect: CGRect(x: -1.6, y: -8, width: 3.2, height: 16), cornerRadius: 1.6), with: .color(Color(red: 0.26, green: 0.15, blue: 0.12)))
    case .snowflake:
      c.rotate(by: .degrees(x * 0.9))
      var p = Path()
      for i in 0..<6 {
        let t = CGAffineTransform(rotationAngle: Double(i) * .pi / 3)
        var arm = Path()
        arm.move(to: .zero)
        arm.addLine(to: CGPoint(x: 0, y: -12))
        for s in [-1.0, 1.0] {
          arm.move(to: CGPoint(x: 0, y: -7))
          arm.addLine(to: CGPoint(x: s * 3.4, y: -10.4))
        }
        p.addPath(arm.applying(t))
      }
      if light { c.stroke(p, with: .color(Color(red: 0.36, green: 0.55, blue: 0.78).opacity(0.75)), style: StrokeStyle(lineWidth: 3.2, lineCap: .round)) }
      c.stroke(p, with: .color(.white), style: StrokeStyle(lineWidth: 1.7, lineCap: .round))
    case .feather:
      c.rotate(by: .degrees(28 + 22 * sin(x * 0.05) + heading * 0.4))
      var vane = Path()
      vane.move(to: CGPoint(x: 0, y: 13))
      vane.addCurve(to: CGPoint(x: 0, y: -17), control1: CGPoint(x: -9, y: 5), control2: CGPoint(x: -8, y: -11))
      vane.addCurve(to: CGPoint(x: 0, y: 13), control1: CGPoint(x: 8, y: -9), control2: CGPoint(x: 8, y: 5))
      c.fill(
        vane,
        with: .linearGradient(
          Gradient(colors: [.white, Color(red: 0.78, green: 0.84, blue: 0.92)]), startPoint: CGPoint(x: 0, y: -16), endPoint: CGPoint(x: 0, y: 13)))
      if light { c.stroke(vane, with: .color(Color(red: 0.55, green: 0.63, blue: 0.74)), lineWidth: 1) }
      var quill = Path()
      quill.move(to: CGPoint(x: 0, y: 19))
      quill.addLine(to: CGPoint(x: 0, y: -13))
      c.stroke(quill, with: .color(Color(red: 0.62, green: 0.69, blue: 0.79)), style: StrokeStyle(lineWidth: 1.2, lineCap: .round))
    }
  }

  // MARK: Vệt xoay

  /// Hai vệt cong đuổi theo đầu và chân lúc lộn người, mờ dần về đuôi.
  private func whirl(in c: GraphicsContext) {
    guard frame.spin > 4, frame.spin < 356 else { return }
    let show = min(1, min(frame.spin, 360 - frame.spin) / 70)
    let mid = CGPoint(x: frame.x, y: -frame.air - 138), tone = light ? Color(red: 0.42, green: 0.40, blue: 0.52) : .white
    for (from, r, width) in [(-90.0, 142.0, 9.0), (90.0, 128.0, 7.0)] {
      let sweep = 96.0, head = from + frame.spin - 24
      var p = Path()
      p.addArc(center: mid, radius: r, startAngle: .degrees(head - sweep), endAngle: .degrees(head), clockwise: false)
      let fade = Gradient(stops: [
        .init(color: tone.opacity(0), location: 0), .init(color: tone.opacity(0.4 * show), location: sweep / 360),
        .init(color: tone.opacity(0), location: sweep / 360 + 0.02),
      ])
      c.stroke(
        p, with: .conicGradient(fade, center: mid, angle: .degrees(head - sweep)), style: StrokeStyle(lineWidth: width, lineCap: .round))
    }
  }

  // MARK: Bụi tiếp đất

  private func dust(in c: GraphicsContext) {
    guard let l = frame.landed, l.force > 0.3, l.since < 0.6 else { return }
    let k = l.since / 0.6, go = 1 - pow(1 - k, 3), fade = pow(1 - k, 1.4) * l.force
    let tone = light ? Color(red: 0.72, green: 0.66, blue: 0.58) : Color(red: 0.86, green: 0.83, blue: 0.78)
    for s in [-1.0, 1.0] {
      for (reach, r) in [(1.0, 15.0), (0.62, 11.0), (1.35, 9.0)] {
        let x = frame.x + s * (46 + 62 * go * reach), y = -4 - 9 * go * reach, size = r * (0.5 + 0.9 * go)
        c.fill(
          Path(ellipseIn: CGRect(x: x - size, y: y - size * 0.7, width: 2 * size, height: 1.4 * size)),
          with: .radialGradient(Gradient(colors: [tone.opacity(0.55 * fade), tone.opacity(0)]), center: CGPoint(x: x, y: y), startRadius: 0, endRadius: size))
      }
    }
  }
}

/// The room's own exercise ball, cut into its skin and its seams so that only the seams turn when it rolls.
///
/// Quả bóng đang có trong phòng (đổi theo bối cảnh), tách vỏ và đường múi: lăn thì chỉ đường múi xoay, vệt sáng đứng yên.
@MainActor
struct KoaPlayBall {
  let skin: [KoaPaint.Op]
  let seams: [KoaPaint.Op]
  /// Tâm và bán kính trong toạ độ phòng.
  let x: Double, y: Double, r: Double

  private static var memo: [String: KoaPlayBall] = [:]

  static func of(_ room: StudioScene.Options) -> KoaPlayBall {
    let key = "\(room.decor["scene"] ?? "") \(room.light) \(room.look)"
    if let hit = memo[key] { return hit }
    let parts = StudioScene.ball(room)
    func plan(_ kids: [KoaRender.Element]) -> [KoaPaint.Op] { KoaPaint.plan(KoaRender.Element("Svg", kids: kids)) }
    let made = KoaPlayBall(skin: plan(parts.skin), seams: plan(parts.seams), x: parts.x, y: parts.y, r: parts.r)
    memo[key] = made
    return made
  }

  /// Chỗ để bóng so với chân Koa, đơn vị của cảnh; không có bóng trong phòng thì từ ngoài khung.
  static func home(_ room: StudioScene.Options, foot: (x: Double, y: Double), unit: Double) -> KoaPlay.Ball {
    guard room.decor["plants"] == nil else { return .offstage }
    let b = of(room)
    return KoaPlay.Ball(x: (b.x - foot.x) / unit, y: (foot.y - b.y) / unit, r: b.r / unit)
  }
}

/// Cả người Koa theo cảnh: co giãn từ bàn chân, xoay quanh giữa thân, rồi dời chỗ.
struct KoaPlayMotion: ViewModifier {
  let frame: KoaPlay.Frame?
  let unit: Double

  func body(content: Content) -> some View {
    let f = frame ?? KoaPlay.Frame()
    content
      .scaleEffect(x: 1 - 0.7 * f.stretch, y: 1 + f.stretch, anchor: .bottom)
      .rotationEffect(.degrees(f.spin), anchor: UnitPoint(x: 0.5, y: 0.54))
      .offset(x: f.x * unit, y: -f.air * unit)
  }
}
