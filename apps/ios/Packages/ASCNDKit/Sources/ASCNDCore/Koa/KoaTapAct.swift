import Foundation

/// How Koa's body answers a touch, by the spot that was touched.
///
/// A pure function of time. Every answer starts and ends at rest, so it can be added on top of whatever pose Koa is in.
/// The head leans into the hand, a poked ear flicks away, the nose scrunches, the belly shakes with laughter behind both
/// hands, a touched foot is pulled up, and a touched hand comes up for a high five.
///
/// Phản ứng của thân theo chỗ chạm (Kiệt 24/12: "sửa luôn điểm chạm ở koa và phản ứng của koa vào các điểm chạm"). Nét mặt,
/// tiếng và câu nói ở `KoaTap.reaction`; ở đây là người, đầu, tai, tay, chân.
public enum KoaTapAct {
  public struct Frame: Sendable {
    public var pose = KoaWalk.Pose()
    /// `nil`: tay để yên như dáng đang có.
    public var limbs: KoaLimbs?
    /// Mắt nhìn đâu và mạnh bao nhiêu (`k`).
    public var look: KoaMath.Gaze?
  }

  /// Giây.
  public static func length(_ zone: KoaTap.Zone) -> Double {
    switch zone {
    case .head: 2.4
    case .arm: 2.6
    case .belly: 2.0
    case .nose, .face, .feet: 1.6
    case .ear, .body: 1.2
    }
  }

  /// `left`: chỗ chạm ở nửa trái màn hình. `streak`: số lần chạm liền trước đó. `free`: tay chân đang rảnh (không cầm tạ,
  /// không ngồi, không đang đi).
  public static func frame(_ zone: KoaTap.Zone, left: Bool, streak: Int, at t: Double, free: Bool) -> Frame {
    var f = Frame()
    let end = length(zone)
    guard t > 0, t < end else { return f }
    let side = left ? -1.0 : 1.0
    let hold = KoaPlay.ease(t / 0.22) * (1 - KoaPlay.ease((t - end + 0.5) / 0.5))
    switch zone {
    case .head:
      // dụi đầu vào tay, tai cụp xuống dễ chịu, người chùng nhẹ
      f.pose.headLag = side * (5 + 1.6 * sin(t * 4.2)) * hold
      f.pose.earLeft = 9 * hold
      f.pose.earRight = 9 * hold
      f.pose.bob = -3 * hold
      f.look = KoaMath.Gaze(x: 0.35 * side, y: -0.4, k: hold)
    case .ear:
      // tai bị chạm giật liên tiếp rồi lắng, đầu né sang bên kia
      let flick = 17 * exp(-3.4 * t) * sin(t * 30) + 7 * hold
      if left { f.pose.earLeft = flick } else { f.pose.earRight = flick }
      f.pose.headLag = -side * 6 * hold
      f.look = KoaMath.Gaze(x: 0.7 * side, y: -0.35, k: hold)
    case .nose:
      if streak >= 2 {
        // "no no no": lắc đầu
        let shake = sin(t * 13) * hold
        f.pose.headLag = 5 * shake
        f.look = KoaMath.Gaze(x: 0.5 * shake, y: 0, k: hold)
      } else {
        // rụt đầu, chun mũi, mắt chụm xuống nhìn mũi
        f.pose.bob = -5 * exp(-3 * t) * sin(min(.pi, t * 9)) - 1.5 * hold
        f.pose.earLeft = 5 * hold
        f.pose.earRight = 5 * hold
        f.look = KoaMath.Gaze(x: 0, y: 0.65, k: hold)
      }
    case .face:
      // áp má vào ngón tay
      f.pose.headLag = side * 6 * hold
      f.pose.sway = side * 1.4 * hold
      f.look = KoaMath.Gaze(x: 0.45 * side, y: 0.1, k: hold)
    case .belly:
      // cười rung cả người, hai tay ôm bụng
      let laugh = hold * (1 - 0.5 * t / end)
      f.pose.bob = -3 * abs(sin(t * 15)) * laugh
      f.pose.sway = 1.8 * sin(t * 7.5) * laugh
      f.pose.headLag = -2 * sin(t * 7.5 - 0.6) * laugh
      if free { f.limbs = arms(.belly, .belly, hold) }
      f.look = KoaMath.Gaze(x: 0, y: 0.5, k: 0.7 * hold)
    case .feet:
      // co bàn chân bị chạm lên, dồn người sang chân kia
      f.look = KoaMath.Gaze(x: 0.3 * side, y: 0.8, k: hold)
      guard free else { break }
      let up = KoaPlay.ease(t / 0.16) * (1 - KoaPlay.ease((t - 0.75) / 0.3))
      f.pose.sway = -side * 3 * up
      f.pose.shift = -side * 4 * up
      var foot = KoaWalk.Foot()
      foot.lift = (13 + 1.5 * sin(t * 22)) * up
      foot.tilt = side * 5 * sin(t * 22) * up
      if left { f.pose.left = foot } else { f.pose.right = foot }
    case .arm:
      // đưa đúng tay ấy lên đập tay: vươn tới, chạm, rồi vẫy
      f.look = KoaMath.Gaze(x: 0.6 * side, y: -0.1, k: hold)
      f.pose.sway = -side * 1.6 * hold
      f.pose.headLag = side * 3 * hold
      guard free else { break }
      let up = KoaPlay.ease(t / 0.3) * (1 - KoaPlay.ease((t - end + 0.5) / 0.45))
      let wave = 14 * sin((t - 0.6) * 11) * KoaPlay.ease((t - 0.6) / 0.2) * (1 - KoaPlay.ease((t - 1.8) / 0.3))
      let hand = KoaPlay.high.swung(wave)
      f.limbs = left ? arms(hand, .rest, up) : arms(.rest, hand, up)
    case .body:
      // giật mình né nhẹ
      let k = exp(-3.2 * t) * sin(min(.pi, t * 8))
      f.pose.bob = -5 * k
      f.pose.sway = -side * 3.4 * hold * exp(-1.2 * t)
      f.look = KoaMath.Gaze(x: 0.7 * side, y: 0.3, k: hold)
    }
    return f
  }

  private static func arms(_ l: KoaArm, _ r: KoaArm, _ k: Double) -> KoaLimbs {
    KoaLimbs(left: l.mixed(from: .rest, k), right: r.mixed(from: .rest, k), leftOver: l == .belly, rightOver: r == .belly)
  }
}

extension KoaArm {
  /// Bàn tay ôm lên bụng.
  static let belly = KoaArm(elbow: Point(53, 208), hand: Point(86, 226))
}
