import ASCNDCore
import ASCNDDesignSystem
import SwiftUI

/// Cảnh của màn đăng nhập (Kiệt 24/12: "người dùng vừa tải app nhìn vào sẽ đánh giá thấp"): ba chữ của khẩu hiệu diễn
/// thành một động tác. Mặt trời mọc (thức dậy) đúng lúc Koa nhún gối rồi đẩy đòn tạ nặng đứng thẳng dậy (tập luyện, vươn
/// lên): nghiến răng khi đẩy, gào khi lên tới đỉnh, rồi nhếch mép nhìn người xem. Vài giây sau làm thêm một lần.
///
/// Chiếm phần cao còn trống giữa logo và khẩu hiệu; chữ cỡ trợ năng làm phần ấy quá thấp thì ẩn, nhường chỗ cho nút.
/// Giảm chuyển động: Koa đứng thẳng với đòn tạ, mặt trời ở sẵn chỗ của nó.
struct AuthScene: View {
  let reduceMotion: Bool
  @Environment(\.scenePhase) private var scenePhase
  @State private var opened = Date.now

  var body: some View {
    GeometryReader { geo in
      let koa = min(geo.size.width * 0.62, geo.size.height * 0.66, 260)
      if koa > 84 {
        TimelineView(.animation(minimumInterval: 1.0 / 60, paused: reduceMotion || scenePhase != .active)) { tl in
          let now = reduceMotion ? AuthLift.still : AuthLift(at: tl.date.timeIntervalSince(opened))
          stage(now, koa: koa, size: geo.size, date: tl.date)
        }
      }
    }
    .accessibilityHidden(true)
  }

  private func stage(_ now: AuthLift, koa: CGFloat, size: CGSize, date: Date) -> some View {
    let floor = size.height - koa * 0.13, mid = size.width / 2
    // Nhún thật: bàn chân đứng yên, cả thân hạ thẳng xuống, không ép bẹp người (Kiệt 24/12). Chân Koa ngắn nên chỉ hạ
    // được chừng này. Đòn tạ đi cùng hai bàn tay.
    let drop = Self.dip * now.depth
    let bar = floor + koa * 0.03 - koa * (300 - KoaBarbell.hand.y - drop) / 240
    var body = KoaWalk.Pose()
    body.bob = -drop
    return ZStack {
      sun(koa * 1.34)
        .position(x: mid, y: floor - koa * (-0.3 + 0.9 * now.sun))
        // Phần dưới chân trời bị sàn che.
        .mask(alignment: .top) { Rectangle().frame(width: 3000, height: floor + 400).offset(y: -400) }
      ground(koa: koa).position(x: mid, y: floor)
      KoaBarbell(plate: koa * 0.52, sag: koa * (0.025 + 0.05 * now.whip))
        .frame(width: min(size.width - 16, koa * 1.66), height: koa * 0.52)
        .position(x: mid, y: bar)
      KoaFigureView(
        expression: now.face, gesture: .rack, gestureFace: false, worn: Self.kit, size: koa, animated: !reduceMotion,
        paper: false, build: 4, walk: body, bleeds: true, groundShadow: false, date: date
      )
      .environment(\.koaAmbience, .sunrise)
      .position(x: mid, y: floor + koa * 0.03 - koa * KoaMath.aspect / 2)
    }
  }

  /// Thân hạ sâu nhất bao nhiêu, theo khung 240 × 300.
  private static let dip = 15.0

  /// Bộ Sức mạnh của tủ đồ: băng đô, áo ba lỗ, băng tay, quần squat, giày cử tạ.
  private static let kit = KoaEmotion.worn(["head_band", "top_tank", "hand_wrap", "bottom_squat", "shoes_lifter"])

  private func sun(_ d: CGFloat) -> some View {
    Circle()
      .fill(
        LinearGradient(
          colors: [Color(red: 1, green: 0.66, blue: 0.28), AuthHero.ember, Color(red: 0.62, green: 0.2, blue: 0.05)],
          startPoint: .top, endPoint: .bottom))
      .frame(width: d, height: d)
      // Ánh hắt ra trời, nhẹ: cảnh sáng nhờ mặt trời chứ không phải đèn màu.
      .background {
        Circle()
          .fill(RadialGradient(colors: [AuthHero.ember.opacity(0.34), .clear], center: .center, startRadius: d * 0.4, endRadius: d * 0.95))
          .frame(width: d * 1.9, height: d * 1.9)
      }
  }

  /// Đường chân trời kéo hết bề ngang màn, sáng nhất dưới mặt trời, và vệt nắng trên sàn.
  private func ground(koa: CGFloat) -> some View {
    ZStack {
      Ellipse()
        .fill(
          EllipticalGradient(
            colors: [AuthHero.ember.opacity(0.3), .clear], center: .center, startRadiusFraction: 0, endRadiusFraction: 0.5))
        .frame(width: koa * 1.9, height: koa * 0.3)
        .mask(alignment: .bottom) { Rectangle().frame(height: koa * 0.15) }
      LinearGradient(
        stops: [
          .init(color: AuthHero.paper.opacity(0.06), location: 0), .init(color: AuthHero.ember.opacity(0.9), location: 0.5),
          .init(color: AuthHero.paper.opacity(0.06), location: 1),
        ], startPoint: .leading, endPoint: .trailing
      )
      .frame(width: max(koa * 3, 460), height: 1)
    }
  }
}

/// Một khung của lần gánh tạ: sâu bao nhiêu, đòn tạ võng bao nhiêu, mặt nào, mặt trời lên tới đâu.
struct AuthLift {
  var depth: Double
  var whip: Double
  var face: KoaFlags.Expression
  var sun: Double

  static let still = AuthLift(depth: 0, whip: 0.3, face: .smug, sun: 1)

  init(depth: Double, whip: Double, face: KoaFlags.Expression, sun: Double) {
    self.depth = depth
    self.whip = whip
    self.face = face
    self.sun = sun
  }

  /// `t` giây từ lúc mở màn. Lần đầu bắt đầu ở đáy; các lần sau cách nhau `period`, đi xuống rồi mới đứng lên.
  init(at t: Double) {
    let period = 7.0, up = 0.7, drive = 1.15
    func ease(_ v: Double) -> Double { let k = min(1, max(0, v)); return k * k * (3 - 2 * k) }
    // mốc trong một lần: 0 = bắt đầu đẩy lên
    let first = t - up
    let n = max(0, ((first + 1.4) / period).rounded(.down)), k = first - n * period
    // nặng: qua điểm khó (giữa đường) chậm lại rồi bật lên
    let p = min(1, max(0, k / drive)), push = ease(p) - 0.09 * sin(p * 2 * .pi)
    let lower = n == 0 ? 1 : ease((k + 1.4) / 1.0)
    depth = k < 0 ? lower : max(-0.03, 1 - push)
    // lên tới đỉnh: hai đầu đòn tạ còn nảy vài nhịp
    let after = k - drive
    whip = after < 0 ? 0.25 + 0.75 * sin(p * .pi) : 0.25 - 0.9 * exp(-after * 3.2) * sin(after * 13)
    face = k < -1.1 && n > 0 ? .smug : k < drive * 0.85 ? .grit : k < drive + 1.3 ? .roar : .smug
    sun = ease(t / (up + drive + 0.5))
  }
}
