import Foundation

/// The little scenes Koa performs on the podium, in place of strolling to the plant or behind the shelf.
///
/// Each one is a short story with a set-up, an effort and a payoff, written as a pure function of time: the same second
/// always gives the same frame, so storyboards, tests and the room draw exactly the same thing. Distances are in units of
/// Koa's 240 × 300 canvas, measured from the spot between the feet: x to the right, y up.
///
/// Các cảnh diễn của Koa trên bục (Kiệt 24/12: "thay vì đi lại cây hay đi ra sau kệ thì làm một cái gì khác hơn ấn tượng
/// hơn"). Mỗi cảnh có mở đầu, gắng sức, kết; nét mặt đi cùng việc đang làm.
public enum KoaPlay {
  public enum Scene: String, Sendable, Hashable, CaseIterable {
    /// Nhảy dây, kết bằng hai cú nhảy đôi.
    case rope
    /// Đứng thăng bằng trên quả bóng tập của phòng.
    case ball
    /// Nhún lấy đà rồi lộn một vòng trên không.
    case flip
    /// Một vị khách nhỏ đậu lên mũi: bướm, đom đóm, bông tuyết hay sợi lông vũ.
    case visitor
    /// Nhún nhảy theo nhạc.
    case groove

    /// Giây.
    public var length: Double {
      switch self {
      case .rope: 13.4
      case .ball: 14.2
      case .flip: 9.2
      case .visitor: 13.0
      case .groove: 14.4
      }
    }
    /// Cảnh tốn sức: không diễn lúc khuya hay khi Koa ít năng lượng.
    public var isIntense: Bool { self == .rope || self == .ball || self == .flip }
  }

  public enum Visitor: String, Sendable, Hashable, CaseIterable {
    case butterfly, firefly, snowflake, feather

    /// Who would really come in now: a snowflake only where snow can reach the podium, a firefly on a clear night, a
    /// butterfly on a clear day, otherwise a feather.
    ///
    /// Vị khách hợp cảnh: tuyết chỉ rơi tới bục khi phòng ngoài trời; đêm quang thì đom đóm, ngày quang thì bướm, còn lại
    /// là sợi lông vũ.
    public static func suited(_ weather: KoaWeather, night: Bool, outdoors: Bool) -> Visitor {
      if weather == .snow, outdoors { return .snowflake }
      guard weather == .clear else { return .feather }
      return night ? .firefly : .butterfly
    }
  }

  /// Quả bóng của phòng: tâm chỗ để (so với chân Koa) và bán kính.
  public struct Ball: Sendable, Hashable {
    public var x: Double, y: Double, r: Double
    public init(x: Double, y: Double, r: Double) { self.x = x; self.y = y; self.r = r }
    /// Phòng không có bóng (đã mua cây khác): bóng lăn vào từ ngoài khung.
    public static let offstage = Ball(x: 400, y: 58, r: 42)
  }

  /// Vẽ gì cùng Koa trong khung này.
  public enum Prop: Sendable, Hashable {
    case none
    /// `turn`: số vòng dây đã quay, phần lẻ 0 = dây sát sàn dưới chân, 0,5 = trên đỉnh đầu. `speed` vòng mỗi giây.
    case rope(turn: Double, speed: Double, alpha: Double)
    /// Tâm bóng, góc lăn (độ), bẹp bao nhiêu 0…1.
    case ball(x: Double, y: Double, r: Double, roll: Double, press: Double)
    /// `beat` góc cánh 0…1; `heading` hướng bay (độ, 0 = thẳng lên).
    case visitor(Visitor, x: Double, y: Double, beat: Double, heading: Double, alpha: Double)
  }

  public enum Sound: Sendable, Hashable, CaseIterable { case hop, land, thud, whoosh, tick, roll, sneeze, sniff, sparkle, music }

  public struct Frame: Sendable, Hashable {
    public var pose = KoaWalk.Pose()
    /// Cả người dời ngang, nhấc lên, và xoay quanh giữa thân (độ).
    public var x = 0.0
    public var air = 0.0
    public var spin = 0.0
    /// Dương: giãn cao, âm: nén xuống.
    public var stretch = 0.0
    /// `nil`: tay buông của bản vẽ.
    public var limbs: KoaLimbs?
    public var expression: KoaFlags.Expression = .content
    /// Đầu và mắt nhìn đâu −1…1; `nil`: để ánh nhìn của phòng lo.
    public var look: KoaMath.Gaze?
    public var prop: Prop = .none
    /// Giây kể từ cú tiếp đất gần nhất và độ mạnh 0…1 của nó.
    public var landed: (since: Double, force: Double)? {
      get { landedAt < 0 ? nil : (landedAt, landedForce) }
      set {
        landedAt = newValue?.since ?? -1
        landedForce = newValue?.force ?? 0
      }
    }
    private var landedAt = -1.0, landedForce = 0.0
    public init() {}

    /// Mặt sàn dưới bàn chân, trong khung 240 × 300.
    public static let floor = 297.0

    /// Where a hand is, from the spot between the feet: what the scene draws in the hand always follows the hand.
    ///
    /// Tâm bàn tay so với chỗ đứng (x phải, y lên), đã tính thân nhún, nghiêng, dời: đồ trong tay luôn đi theo tay.
    public func hand(left: Bool) -> (x: Double, y: Double)? {
      guard let limbs else { return nil }
      let h = (left ? limbs.left : limbs.right).hand, hx = left ? h.x : 240 - h.x
      let p = KoaMath.mul(KoaMath.insetMat, KoaRender.bodyMat(pose))
      let cx = p[0] * hx + p[2] * h.y + p[4], cy = p[1] * hx + p[3] * h.y + p[5]
      return (cx - 120 + x, Self.floor - cy + air)
    }
  }

  // MARK: - Đường khoá

  static func ease(_ v: Double) -> Double { let k = min(1, max(0, v)); return k * k * (3 - 2 * k) }

  /// Giá trị theo các mốc (giây, giá trị), chuyển êm giữa hai mốc.
  static func track(_ t: Double, _ keys: [(Double, Double)]) -> Double {
    guard let first = keys.first, let last = keys.last else { return 0 }
    if t <= first.0 { return first.1 }
    if t >= last.0 { return last.1 }
    let i = keys.firstIndex { $0.0 > t }!
    let a = keys[i - 1], b = keys[i]
    return a.1 + (b.1 - a.1) * ease((t - a.0) / (b.0 - a.0))
  }

  static func pick<V>(_ t: Double, _ keys: [(Double, V)]) -> V { (keys.last { $0.0 <= t } ?? keys[0]).1 }

  /// One jump: when the feet leave, how long they stay off the floor, how high.
  struct Jump { let at: Double, air: Double, height: Double }

  /// Bay theo parabol; trước đó khuỵu lấy đà, chạm sàn thì lún rồi bật về.
  static func jumps(_ t: Double, _ all: [Jump], into f: inout Frame, load: Double = 0.2) {
    for j in all {
      let force = min(1, j.height / 90)
      let u = (t - j.at) / j.air
      if u >= 0, u <= 1 {
        f.air += 4 * j.height * u * (1 - u)
        // giãn lúc vừa rời sàn và lúc sắp chạm
        f.stretch += (0.03 + 0.05 * force) * pow(abs(2 * u - 1), 1.5)
        let tuck = sin(.pi * u) * (0.4 + 0.6 * force)
        f.pose.left.tilt += 12 * tuck
        f.pose.right.tilt -= 12 * tuck
        f.pose.left.x += 3 * tuck
        f.pose.right.x -= 3 * tuck
      }
      let before = j.at - t, prep = load * (0.6 + force)
      if before > 0, before < prep {
        let k = sin(.pi * pow(1 - before / prep, 0.8))
        f.pose.bob -= (4 + 13 * force) * k
        f.stretch -= 0.05 * force * k
      }
      let after = t - j.at - j.air
      if after >= 0, after < 0.6 {
        // lún xuống trong một phần hai mươi giây đầu, không sụp trong một khung
        let k = exp(-7 * after) * cos(after * 13) * ease(after / 0.06)
        f.pose.bob -= (4 + 13 * force) * max(0, k)
        f.stretch -= (0.03 + 0.09 * force) * k
        if f.landed == nil || after < f.landed!.since { f.landed = (after, force) }
      }
    }
  }

  // MARK: - Tay

  typealias P = KoaArm.Point
  static let side = KoaArm(elbow: P(55, 205), hand: P(35, 212))
  static let open = KoaArm(elbow: P(52, 188), hand: P(22, 168))
  static let high = KoaArm(elbow: P(50, 172), hand: P(35, 137))
  static let level = KoaArm(elbow: P(52, 192), hand: P(21, 190))
  static let low = KoaArm(elbow: P(54, 203), hand: P(28, 212))
  static let back = KoaArm(elbow: P(56, 200), hand: P(38, 220))
  static let tuck = KoaArm(elbow: P(56, 207), hand: P(68, 235))
  static let punch = KoaArm(elbow: P(51, 187), hand: P(38, 156))
  static let guardUp = KoaArm(elbow: P(55, 206), hand: P(40, 184))

  static func arm(_ t: Double, _ keys: [(Double, KoaArm)]) -> (arm: KoaArm, over: Bool) {
    guard let first = keys.first, let last = keys.last else { return (.rest, false) }
    if t <= first.0 { return (first.1, first.1 == .hip) }
    if t >= last.0 { return (last.1, last.1 == .hip) }
    let i = keys.firstIndex { $0.0 > t }!
    let a = keys[i - 1], b = keys[i]
    return (b.1.mixed(from: a.1, ease((t - a.0) / (b.0 - a.0))), a.1 == .hip || b.1 == .hip)
  }

  static func limbs(_ l: (arm: KoaArm, over: Bool), _ r: (arm: KoaArm, over: Bool)) -> KoaLimbs? {
    if l.arm == .rest, r.arm == .rest { return nil }
    return KoaLimbs(left: l.arm, right: r.arm, leftOver: l.over, rightOver: r.over)
  }

  // MARK: - Khung

  /// Khung của cảnh ở giây `t`. `guest` chỉ dùng cho `visitor`, `ball` cho `ball`.
  public static func frame(_ scene: Scene, at t: Double, ball: Ball = .offstage, guest: Visitor = .butterfly) -> Frame {
    switch scene {
    case .rope: rope(t)
    case .ball: balance(t, ball)
    case .flip: flip(t)
    case .visitor: visitor(t, guest)
    case .groove: groove(t)
    }
  }

  // MARK: Nhảy dây

  /// Lúc Koa ở đỉnh từng cú nhảy: năm cú thong thả, bốn cú nhanh, một cú lấy nhịp.
  private static let easy = [1.6, 2.22, 2.84, 3.46, 4.08], quick = [4.6, 5.08, 5.56, 6.04]
  /// Cú nhảy đôi: rời sàn lúc nào; dây qua chân hai lần trong một lần bay.
  private static let doubles = [6.62, 7.86]
  private static let doubleAir = 0.74

  private static let ropeKeys: [(Double, Double)] = {
    var k: [(Double, Double)] = [(1.0, 0.06)]
    var n = 1.0
    for a in easy + quick { k.append((a, n)); n += 1 }
    for d in doubles {
      k.append((d + doubleAir * 0.24, n)); n += 1
      k.append((d + doubleAir * 0.76, n)); n += 1
    }
    // vòng cuối: dây qua đầu rồi hạ xuống trước mũi chân
    k.append((9.5, n - 0.07))
    return k
  }()

  static func ropeTurn(_ t: Double) -> (turn: Double, speed: Double) {
    let k = ropeKeys
    if t <= k[0].0 { return (k[0].1, 0) }
    if t >= k[k.count - 1].0 { return (k[k.count - 1].1, 0) }
    let i = k.firstIndex { $0.0 > t }!
    let a = k[i - 1], b = k[i], speed = (b.1 - a.1) / (b.0 - a.0), u = (t - a.0) / (b.0 - a.0)
    // khởi động từ đứng yên; vòng cuối chậm dần
    if i == 1 { return (a.1 + (b.1 - a.1) * u * u * (1.6 - 0.6 * u), speed * u) }
    if i == k.count - 1 { return (a.1 + (b.1 - a.1) * (1 - pow(1 - u, 2)), speed * (1 - u)) }
    return (a.1 + (b.1 - a.1) * u, speed)
  }

  private static func rope(_ t: Double) -> Frame {
    var f = Frame()
    jumps(t, easy.map { Jump(at: $0 - 0.18, air: 0.36, height: 17) } + quick.map { Jump(at: $0 - 0.155, air: 0.31, height: 14) }, into: &f, load: 0.14)
    jumps(t, doubles.map { Jump(at: $0, air: doubleAir, height: 74) }, into: &f, load: 0.2)
    let r = ropeTurn(t), alpha = ease((t - 0.35) / 0.4) * (1 - ease((t - 9.6) / 0.5))
    if alpha > 0 { f.prop = .rope(turn: r.turn, speed: r.speed, alpha: alpha) }
    // cổ tay xoay nhỏ theo dây
    let a = r.turn * 2 * .pi, wrist = min(1, r.speed / 1.6)
    var hold = side
    hold.hand = P(side.hand.x - 2.6 * sin(a) * wrist, side.hand.y + 3.4 * cos(a) * wrist)
    let keys: [(Double, KoaArm)] = [(0.2, .rest), (0.75, hold), (9.7, hold), (10.3, .rest), (10.8, .hip), (12.4, .hip), (13.0, .rest)]
    let one = arm(t, keys)
    f.limbs = limbs(one, one)
    // mệt mà vui: ngực phập phồng sau hai cú nhảy đôi
    let puffing = ease((t - 9.2) / 0.5) * (1 - ease((t - 12.2) / 0.8))
    f.pose.bob += 2.2 * sin((t - 9.2) * 8.5) * puffing
    f.pose.sway = track(t, [(4.3, 0), (4.6, 1.2), (5.1, -1.2), (5.6, 1.2), (6.1, 0), (10.6, 0), (11.2, -2.5), (12.4, -2.5), (13, 0)])
    f.look = KoaMath.Gaze(x: track(t, [(10.6, 0), (11.2, 0.2), (12.4, 0)]), y: track(t, [(0, 0), (0.4, 0.75), (1.2, 0.5), (1.7, 0), (6.1, 0), (6.4, 0.3), (6.8, -0.15), (9.2, 0), (9.6, 0.45), (10.2, 0)]), k: 1)
    f.expression = pick(t, [(0, .content), (1.4, .happy), (4.35, .focus), (6.62, .oof), (7.5, .puff), (7.86, .oof), (8.62, .puff), (9.3, .pant), (10.9, .grin), (12.7, .content)])
    return f
  }

  // MARK: Thăng bằng trên bóng

  private static func balance(_ t: Double, _ home: Ball) -> Frame {
    var f = Frame()
    let r = 44.0
    // bóng: khẽ rung, lăn tới, nảy lên bục, dừng cạnh Koa; cõng Koa qua lại; rồi lăn về
    let rideFrom = 3.5, rideTo = 10.1
    var bx = track(t, [(0.7, home.x), (1.75, 205), (2.5, 78), (2.9, 74), (rideFrom, 74), (4.6, -6), (5.5, 26), (6.3, -20), (6.95, 30), (7.5, -24), (8.05, 14), (8.6, 0), (rideTo, 0)])
    var by = r, size = r
    if t < 1.75 {
      let k = ease((t - 0.7) / 1.05)
      size = home.r + (r - home.r) * k
      by = home.y + (r - home.y) * k + 34 * 4 * max(0, min(1, (t - 1.25) / 0.5)) * (1 - max(0, min(1, (t - 1.25) / 0.5)))
      if t < 0.7 { bx += 2.2 * sin(t * 26) * ease(t / 0.25) }
    } else if t < 2.3 {
      let u = (t - 1.75) / 0.55
      by = r + 14 * 4 * u * (1 - u)
    }
    if t > rideTo {
      let u = t - rideTo
      bx = track(u, [(0, 0), (0.25, 10), (1.15, 205), (1.95, home.x + 5), (2.3, home.x)])
      let k = ease((u - 1.05) / 0.9), hop = max(0, min(1, (u - 1.05) / 0.55))
      size = r + (home.r - r) * k
      by = r + (home.y - r) * k + 22 * 4 * hop * (1 - hop)
    }
    let riding = t >= rideFrom && t < rideTo
    // ba cú nhún trên bóng ở đoạn kết
    let bounces = [8.75, 9.2].map { Jump(at: $0, air: 0.34, height: 16) }
    var press = 0.0
    if riding {
      jumps(t, bounces, into: &f, load: 0.16)
      let since = t - rideFrom
      press = 0.55 + 0.45 * exp(-6 * since) * cos(since * 15) + (f.air > 0 ? -0.5 : 0) + max(0, -f.stretch) * 4
    }
    press = min(1, max(0, press))
    f.prop = .ball(x: bx, y: by - (riding ? r * 0.07 * press : 0), r: size, roll: (bx - home.x) / r * 180 / .pi, press: press)
    let top = 2 * r * (1 - 0.07 * press) - 5

    // Koa: nhảy lên, đứng trên bóng, nhảy xuống trước bục
    if t < rideFrom {
      let at = 2.95, u = max(0, (t - at) / (rideFrom - at))
      jumps(t, [Jump(at: at, air: rideFrom - at, height: 62)], into: &f, load: 0.26)
      f.x = 74 * ease(u)
      f.air += top * u
    } else if t < rideTo {
      f.x = bx
      f.air += top
    } else {
      let air = 0.62, u = min(1, (t - rideTo) / air)
      f.air = 0
      jumps(t, [Jump(at: rideTo, air: air, height: 46)], into: &f)
      f.air += top * (1 - u)
    }
    if t < rideTo, t > rideTo - 0.3 { f.pose.bob -= 12 * sin(.pi * (t - rideTo + 0.3) / 0.3) }
    // giữ thăng bằng: người nghiêng ngược phía bóng chạy, chân bước lách tách, tay chèo
    let hold = ease((t - rideFrom) / 0.25) * (1 - ease((t - 8.4) / 0.4))
    let v = (track(t + 0.05, wobble) - track(t - 0.05, wobble)) / 0.1
    f.pose.sway += -7 * v * hold
    f.pose.headLag += 5 * v * hold
    let step = sin(t * 17) * min(1, abs(v) * 1.4) * hold
    f.pose.left.lift += 6 * max(0, step)
    f.pose.right.lift += 6 * max(0, -step)
    let panic = ease((t - 5.9) / 0.3) * (1 - ease((t - 8.0) / 0.4))
    func paddle(_ s: Double) -> KoaArm {
      // một tay lên thì tay kia xuống; lúc hoảng quạt nhanh
      let w = min(1, max(-1, s * v * 1.1 + s * panic * 0.8 * sin(t * 15)))
      return w >= 0 ? open.mixed(from: level, w) : low.mixed(from: level, -w)
    }
    func keys(_ s: Double) -> [(Double, KoaArm)] {
      let p = paddle(s)
      return [(2.6, .rest), (2.9, back), (3.2, high), (3.6, p), (8.3, p), (8.7, high), (9.7, high), (10.05, back), (10.4, open), (10.9, open), (11.3, .rest)]
    }
    var left = arm(t, keys(1)), right = arm(t, keys(-1))
    if t > 11.4 {
      // vẫy theo quả bóng đang lăn về
      let wave = KoaArm(elbow: P(47, 184), hand: P(29, 150)).swung(13 * sin((t - 11.9) * 10) * ease((t - 11.8) / 0.2) * (1 - ease((t - 13) / 0.2)))
      right = arm(t, [(11.4, .rest), (11.85, wave), (13.1, wave), (13.6, .rest)])
      left = (.rest, false)
    }
    f.limbs = limbs(left, right)
    f.pose.turn = track(t, [(0.2, 0), (0.6, 0.7), (2.6, 0.5), (3.4, 0), (10.9, 0), (11.4, 0.6), (13.2, 0.6), (13.8, 0)])
    f.look = KoaMath.Gaze(
      x: track(t, [(0.1, 0), (0.45, 0.9), (2.3, 0.6), (3.3, 0.1), (5.4, 0), (10.9, 0), (11.3, 0.9), (13.1, 0.9), (13.7, 0)]),
      y: track(t, [(0.1, 0), (0.45, 0.3), (2.4, 0.75), (2.9, 0.5), (3.5, 0.7), (4.6, 0.55), (5.9, 0.8), (8.0, 0.6), (8.5, -0.05), (10.6, 0), (11.3, 0.25), (13.7, 0)]), k: 1)
    f.expression = pick(t, [(0, .content), (0.35, .surprised), (1.3, .happy), (2.6, .focus), (3.5, .oops), (4.7, .focus), (5.9, .yikes), (8.15, .warm), (8.6, .delighted), (9.65, .grin), (10.1, .oof), (10.75, .grin), (13.4, .content)])
    return f
  }

  /// Cùng đường với bóng lúc cõng Koa, chia cho 44 để ra độ nghiêng.
  private static let wobble: [(Double, Double)] = [(3.5, 1.7), (4.6, -0.14), (5.5, 0.6), (6.3, -0.46), (6.95, 0.7), (7.5, -0.55), (8.05, 0.32), (8.6, 0)]

  // MARK: Lộn một vòng

  static let leap = (at: 3.0, air: 1.02)

  private static func flip(_ t: Double) -> Frame {
    var f = Frame()
    let (at, air) = leap
    jumps(t, [Jump(at: 1.0, air: 0.4, height: 24), Jump(at: 1.75, air: 0.52, height: 46)], into: &f)
    jumps(t, [Jump(at: at, air: air, height: 165)], into: &f, load: 0.42)
    jumps(t, [Jump(at: 6.0, air: 0.38, height: 26)], into: &f)
    let u = (t - at) / air
    if u > 0, u < 1 {
      // xoay nhanh nhất lúc cuộn người ở đỉnh, chậm lại trước khi chạm sàn
      let k = min(1, max(0, (u - 0.1) / 0.76))
      f.spin = 360 * (k * 0.35 + ease(k) * 0.65)
      // cuộn tròn: người thu ngắn, hai chân co lên sát bụng
      let curl = ease((u - 0.1) / 0.25) * (1 - ease((u - 0.66) / 0.24))
      f.stretch -= 0.17 * curl
      f.pose.left.lift += 24 * curl
      f.pose.right.lift += 24 * curl
      f.pose.left.x += 7 * curl
      f.pose.right.x -= 7 * curl
    }
    // tiếp đất còn đà: chao hai cái rồi đứng vững
    let w = t - at - air
    if w > 0, w < 1.7 {
      let k = exp(-1.9 * w) * ease(w / 0.12)
      f.pose.sway += 6.5 * sin(w * 7) * k
      f.pose.headLag += 6 * sin(w * 7 - 0.8) * k
    }
    let sway = max(-1, min(1, f.pose.sway / 5))
    let l = level.mixed(from: sway > 0 ? open : low, 1 - abs(sway)), r = level.mixed(from: sway > 0 ? low : open, 1 - abs(sway))
    func keys(_ mid: KoaArm) -> [(Double, KoaArm)] {
      [(0.55, .rest), (0.85, back), (1.15, guardUp), (1.6, back), (1.95, open), (2.35, back), (2.95, back), (3.16, high), (3.34, tuck), (3.72, tuck),
       (3.98, mid), (5.4, mid), (5.95, back), (6.2, high), (6.5, open), (7.9, open), (8.5, .rest)]
    }
    f.limbs = limbs(arm(t, keys(l)), arm(t, keys(r)))
    f.pose.sway += track(t, [(6.4, 0), (6.8, -3), (7.9, -3), (8.4, 0)])
    f.look = KoaMath.Gaze(x: 0, y: track(t, [(0, 0), (0.4, -0.7), (0.9, 0), (2.4, 0), (2.7, -0.65), (3.1, -0.4), (3.9, 0.6), (4.6, 0.3), (5.4, 0)]), k: 1)
    f.expression = pick(t, [(0, .content), (0.35, .focus), (3.05, .oof), (4.02, .oops), (5.35, .surprised), (5.8, .delighted), (6.95, .grin), (8.3, .content)])
    return f
  }

  // MARK: Vị khách nhỏ

  /// Đỉnh mũi so với chân (đơn vị khung, đã tính phần lùi vào khung).
  static let nose = (x: 0.0, y: 161.0)
  static let perch = (from: 5.0, to: 8.3)

  static func path(_ t: Double, _ v: Visitor) -> (x: Double, y: Double) {
    let drift = v == .feather || v == .snowflake
    // từ góc trên bên phải, lượn quanh đầu rồi đậu; bị hắt hơi thổi bay lên trái
    let xs: [(Double, Double)] = drift
      ? [(0, 120), (1.2, 40), (2.3, 105), (3.4, -10), (4.3, 34), (perch.from, nose.x), (perch.to, nose.x)]
      : [(0, 235), (1.3, 120), (2.2, 40), (3.1, -92), (4.0, -30), (perch.from, nose.x), (perch.to, nose.x)]
    let ys: [(Double, Double)] = drift
      ? [(0, 380), (1.2, 322), (2.3, 288), (3.4, 252), (4.3, 222), (perch.from, nose.y + 8), (perch.to, nose.y + 8)]
      : [(0, 300), (1.3, 262), (2.2, 300), (3.1, 236), (4.0, 262), (perch.from, nose.y + 8), (perch.to, nose.y + 8)]
    if t > perch.to {
      // cú hắt hơi: bắn đi ngay, lộn vài vòng rồi lấy lại thăng bằng và bay ra
      let w = t - perch.to, puff = 1 - exp(-5.5 * w), go = ease((w - 1.1) / 2.6)
      return (nose.x - 104 * puff - 150 * go, nose.y + 8 + 92 * puff + 100 * go + 7 * sin(w * 4.4) * ease((w - 0.5) / 0.6))
    }
    let flying = t < perch.from ? 1 - ease((t - perch.from + 0.7) / 0.7) : 0
    return (track(t, xs) + 4 * sin(t * 3.1) * flying, track(t, ys) + (drift ? 3 : 7) * sin(t * (drift ? 2.2 : 5.2)) * flying)
  }

  private static func visitor(_ t: Double, _ v: Visitor) -> Frame {
    var f = Frame()
    let p = path(t, v), q = path(t + 0.06, v)
    let sitting = t >= perch.from && t < perch.to
    let alpha = ease(t / 0.6) * (1 - ease((t - 11.5) / 0.7))
    let beat = sitting ? 0.5 + 0.5 * sin(t * 2.4) : 0.5 + 0.5 * sin(t * 24)
    if alpha > 0 {
      f.prop = .visitor(v, x: p.x, y: p.y, beat: beat, heading: sitting ? 0 : t > perch.to && t < perch.to + 0.9 ? -540 * (1 - pow(1 - (t - perch.to) / 0.9, 2)) : max(-50, min(50, (q.x - p.x) * 12)), alpha: alpha)
    }
    // nhìn theo; đậu trên mũi thì hai mắt nhìn xuống mũi, người đứng im phăng phắc
    let follow = min(1, ease(t / 0.8)) * (1 - ease((t - 11.6) / 0.7))
    let gx = max(-1, min(1, p.x / 110)), gy = max(-0.9, min(0.9, (nose.y + 14 - p.y) / 110))
    f.look = KoaMath.Gaze(x: gx * follow, y: (sitting ? 0.62 : gy) * follow, k: 1)
    f.pose.headLag = track(t, [(0.4, 0), (1.4, 3), (3.1, -4), (4.4, 0), (perch.from, 0), (5.9, -3), (7.0, -3), (7.4, 0)])
    // ngứa mũi: mũi giật, lấy hơi ngả ra sau, rồi hắt hơi
    let sneeze = perch.to
    let tickle = ease((t - 6.9) / 0.4) * (1 - ease((t - 7.5) / 0.2))
    f.pose.headLag += 1.3 * sin(t * 34) * tickle
    let inhale = ease((t - 7.45) / 0.7) * (1 - ease((t - sneeze) / 0.07))
    f.stretch += 0.045 * inhale
    f.pose.bob += 3 * inhale
    let w = t - sneeze
    if w >= 0, w < 1 {
      let k = exp(-5 * w) * cos(w * 11) * ease(w / 0.07)
      f.pose.bob -= 15 * max(0, k)
      f.stretch -= 0.12 * k
      f.pose.headLag += 5 * exp(-4 * w) * sin(w * 16)
    }
    let still = KoaArm(elbow: P(55, 203), hand: P(32, 206))
    f.limbs = {
      let k: [(Double, KoaArm)] = [(4.4, .rest), (5.1, still), (7.3, still), (8.1, back), (8.4, tuck), (8.9, .rest)]
      let one = arm(t, k)
      guard t > 9.6 else { return limbs(one, one) }
      let wave = KoaArm(elbow: P(47, 184), hand: P(29, 150)).swung(12 * sin((t - 10.2) * 9.5) * ease((t - 10.1) / 0.2) * (1 - ease((t - 11.5) / 0.2)))
      return limbs(arm(t, [(9.6, .rest), (10.1, wave), (11.6, wave), (12.1, .rest)]), (.rest, false))
    }()
    f.expression = pick(t, [(0, .content), (0.9, .happy), (4.6, .surprised), (5.7, .warm), (6.95, .oops), (7.5, .puff), (sneeze, .oof), (8.95, .surprised), (9.7, .sheepish), (10.3, .happy), (12.3, .content)])
    // mặt cười khép mắt thì không thấy mắt nhìn mũi: đậu xong vẫn mở mắt
    if t >= 5.7, t < 6.95 { f.expression = .happy }
    return f
  }

  // MARK: Nhún nhảy

  /// Giây mỗi phách (100 nhịp / phút, cùng tệp nhạc `koa-groove`).
  public static let beat = 0.6

  private static func groove(_ t: Double) -> Frame {
    var f = Frame()
    let b = t / beat, k = b - b.rounded(.down)
    // mỗi phách một cú nhún: xuống đúng phách, lên giữa phách
    let on = ease(b / 1.5) * (1 - ease((b - 21.5) / 1.2))
    f.pose.bob = (-9 * exp(-4.2 * k) + 3 * sin(.pi * k)) * on
    f.stretch = (-0.04 * exp(-5 * k) + 0.02 * sin(.pi * k)) * on
    let swing = sin(.pi * (b - 0.12))  // một vòng trái phải mỗi hai phách
    f.pose.headLag = 3.5 * sin(.pi * b - 0.7) * on
    f.pose.earLag = 3 * sin(.pi * b - 1.4) * on
    func pump(_ a: KoaArm, _ c: KoaArm, _ s: Double) -> KoaArm { c.mixed(from: a, 0.5 + 0.5 * s) }
    var l = guardUp, r = guardUp
    switch b {
    case ..<10:
      // bước sang hai bên, tay co đánh so le
      f.pose.sway = 5 * swing * on
      f.x = 27 * swing * ease((b - 1) / 2) * (1 - ease((b - 9) / 1))
      f.pose.left.lift = 14 * max(0, swing) * on
      f.pose.right.lift = 14 * max(0, -swing) * on
      l = pump(side, guardUp, swing)
      r = pump(side, guardUp, -swing)
    case ..<16:
      // giơ tay so le theo phách
      f.pose.sway = 5.5 * swing
      f.x = 12 * swing * ease((b - 10) / 1) * (1 - ease((b - 15) / 1))
      l = pump(low, high, swing)
      r = pump(low, high, -swing)
      f.pose.left.lift = 12 * max(0, -swing)
      f.pose.right.lift = 12 * max(0, swing)
    case ..<19:
      // chống hông lắc nhanh gấp đôi
      f.pose.sway = 5.5 * sin(2 * .pi * (b - 16)) * ease((b - 16) / 0.4) * (1 - ease((b - 18.5) / 0.5))
      f.pose.shift = 5 * sin(2 * .pi * (b - 16)) * ease((b - 16) / 0.4) * (1 - ease((b - 18.5) / 0.5))
    default: break
    }
    func keys(_ a: KoaArm) -> [(Double, KoaArm)] {
      [(0.3, .rest), (1.2, a), (15.6 * beat, a), (16.0 * beat, .rest), (16.5 * beat, .hip), (18.4 * beat, .hip), (18.8 * beat, .rest), (19.25 * beat, back),
       (19.7 * beat, high), (20.4 * beat, high), (20.9 * beat, open), (22.4 * beat, open), (23.4 * beat, .rest)]
    }
    f.limbs = limbs(arm(t, keys(l)), arm(t, keys(r)))
    var end = Frame()
    jumps(t, [Jump(at: 19.4 * beat, air: 0.5, height: 48)], into: &end)
    f.air = end.air
    f.stretch += end.stretch
    f.pose.bob += end.pose.bob
    f.pose.left.tilt += end.pose.left.tilt
    f.pose.right.tilt += end.pose.right.tilt
    f.landed = end.landed
    f.pose.sway += track(b, [(20.6, 0), (21, -3.4), (22.4, -3.4), (23.4, 0)])
    f.look = KoaMath.Gaze(x: 0.35 * swing * on * (b < 16 ? 1 : 0), y: b < 10 ? 0.08 : 0, k: 1)
    f.expression = pick(b, [(0, .content), (1, .happy), (10, .grin), (14.5, .happy), (19.2, .delighted), (21, .grin), (22.6, .warm), (23.6, .content)])
    return f
  }

  // MARK: - Dừng giữa chừng

  /// Whether the scene can stop at this frame; only the somersault has to land first.
  public static func canLeave(_ scene: Scene, _ f: Frame) -> Bool { scene != .flip || f.air == 0 }
  /// Giây để đồ của cảnh rời đi hết.
  public static let leaving = 0.9

  /// The scene cut short, `s` seconds after the viewer asked for something else: feet back on the podium first, then the
  /// prop goes where it belongs.
  ///
  /// Người xem gọi giữa cảnh: Koa hạ chân về bục, tay buông, dây tan đi, bóng lăn về chỗ, vị khách bay đi.
  public static func leave(_ f: Frame, after s: Double, ball home: Ball = .offstage) -> Frame {
    var out = Frame()
    let k = 1 - ease(s / 0.42), q = min(1, s / 0.36)
    out.expression = f.expression
    out.pose = f.pose.scaled(k)
    out.x = f.x * k
    out.stretch = f.stretch * k
    if f.air > 0 {
      out.air = f.air * (1 - q * q) + (f.air > 30 ? 60 * q * (1 - q) : 0)
      if s >= 0.36, f.air > 12 {
        let w = s - 0.36
        out.stretch -= 0.06 * exp(-8 * w) * cos(w * 13)
        out.landed = (w, min(0.6, f.air / 120))
      }
    }
    if let l = f.limbs, k > 0 { out.limbs = KoaLimbs(left: l.left.mixed(from: .rest, k), right: l.right.mixed(from: .rest, k), leftOver: l.leftOver, rightOver: l.rightOver) }
    if let g = f.look { out.look = KoaMath.Gaze(x: g.x * k, y: g.y * k, k: 1) }
    let gone = ease(s / leaving)
    switch f.prop {
    case .none: break
    case .rope(let turn, _, let alpha): if out.limbs != nil { out.prop = .rope(turn: turn, speed: 0, alpha: alpha * k) }
    case .ball(let x, let y, let r, let roll, _):
      let nx = x + (home.x - x) * gone
      out.prop = .ball(x: nx, y: y + (home.y - y) * gone, r: r + (home.r - r) * gone, roll: roll + (nx - x) / 44 * 180 / .pi, press: 0)
    case .visitor(let v, let x, let y, _, _, let alpha):
      let side = x > 0 ? 1.0 : -1.0
      out.prop = .visitor(v, x: x + side * 170 * gone, y: y + 120 * gone, beat: 0.5 + 0.5 * sin(s * 24), heading: side * 30, alpha: alpha * (1 - gone))
    }
    return out
  }

  // MARK: - Tiếng

  /// Mốc tiếng của cảnh, để app phát khi đồng hồ đi qua.
  static func marks(_ scene: Scene) -> [(Double, Sound)] {
    switch scene {
    case .rope:
      var all: [(Double, Sound)] = []
      for a in easy { all += [(a, .tick), (a + 0.18, .land)] }
      for a in quick { all += [(a, .tick), (a + 0.155, .land)] }
      for d in doubles { all += [(d, .hop), (d + doubleAir * 0.24, .tick), (d + doubleAir * 0.76, .tick), (d + doubleAir, .land)] }
      return all
    case .ball:
      return [(0.75, .roll), (1.75, .land), (2.95, .hop), (3.5, .land), (8.75, .hop), (9.2, .hop), (10.1, .hop), (10.25, .roll), (10.72, .land), (11.7, .land)]
    case .flip:
      return [(1.0, .hop), (1.4, .land), (1.75, .hop), (2.27, .land), (leap.at, .hop), (leap.at + 0.2, .whoosh), (leap.at + leap.air, .thud), (6.0, .hop), (6.38, .land)]
    case .visitor: return [(perch.from, .sparkle), (7.5, .sniff), (perch.to, .sneeze)]
    case .groove: return [(0, .music), (19.4 * beat + 0.5, .land)]
    }
  }

  public static func sounds(_ scene: Scene, from a: Double, to b: Double) -> [Sound] {
    marks(scene).filter { $0.0 >= a && $0.0 < b }.map(\.1)
  }
}

/// Both arms given joint by joint, for a scene that moves them freely.
///
/// Hai tay theo khớp do cảnh đưa vào (`KoaPlay`), cả hai ghi theo bên trái màn hình.
public struct KoaLimbs: Sendable, Hashable {
  public var left: KoaArm
  public var right: KoaArm
  /// Tay này nằm trên áo (chống hông).
  public var leftOver: Bool
  public var rightOver: Bool

  public init(left: KoaArm, right: KoaArm, leftOver: Bool = false, rightOver: Bool = false) {
    self.left = left
    self.right = right
    self.leftOver = leftOver
    self.rightOver = rightOver
  }

  func over(left l: Bool) -> Bool { l ? leftOver : rightOver }
  /// Bàn tay lên tầm má: vẽ trên đầu.
  func head(left l: Bool) -> Bool { !over(left: l) && (l ? left : right).hand.y < 196 }
  public var inFront: Bool { head(left: true) || head(left: false) }
}

extension KoaWalk.Pose {
  func scaled(_ k: Double) -> KoaWalk.Pose { KoaWalk.Pose().adding(self, k) }

  /// This pose with `k` of another laid on top: a scene moves the body on top of breathing and standing.
  ///
  /// Cộng thêm dáng của cảnh lên dáng đứng của Koa (thở, dịch trọng tâm vẫn còn).
  public func adding(_ o: KoaWalk.Pose, _ k: Double = 1) -> KoaWalk.Pose {
    var p = self
    for f in [\KoaWalk.Pose.left, \.right] {
      p[keyPath: f].x += o[keyPath: f].x * k
      p[keyPath: f].lift += o[keyPath: f].lift * k
      p[keyPath: f].tilt += o[keyPath: f].tilt * k
    }
    for v in [\KoaWalk.Pose.bob, \.sway, \.lean, \.turn, \.shift, \.headLag, \.earLag, \.earLeft, \.earRight] {
      p[keyPath: v] += o[keyPath: v] * k
    }
    return p
  }
}
