import Foundation

/// Koa getting dressed: a pure function of time. Every slot has its own way on and off (a hat drops on the head, shorts
/// are jumped into, shoes go on one foot at a time) and the body answers the garment. Pieces that change together
/// overlap instead of queueing, and a change made half way keeps the pieces already on their way.
///
/// Koa mặc và tháo đồ (Kiệt 23/12: "làm lại động tác mặc đồ của koa"). Trước đây món nào cũng bật hiện trên người rồi
/// Koa dang tay lắc 4,2 giây. Nay mỗi loại đồ một đường đi: nón rơi xuống đầu, áo tròng từ sau đầu xuống, quần thì Koa
/// nhảy vào, giày xỏ từng chân, băng cổ tay luồn từ bàn tay lên. Tay chỉ xoay ở vai, không co giãn thân.
public struct KoaDressing: Sendable, Hashable {
  /// Where a piece is, measured from its place on the body (units of the figure).
  ///
  /// Món đồ đang lệch chỗ của nó bao nhiêu (đơn vị hình).
  public struct Garment: Sendable, Hashable {
    public var x = 0.0
    public var y = 0.0
    public var turn = 0.0
    public var opacity = 1.0
    /// Vải xẹp xuống sàn: 0 như khi mặc, 1 nằm bẹp (chỉ món đồ, không bao giờ là Koa).
    public var flat = 0.0
    public init(x: Double = 0, y: Double = 0, turn: Double = 0, opacity: Double = 1, flat: Double = 0) {
      self.flat = flat
      self.x = x
      self.y = y
      self.turn = turn
      self.opacity = opacity
    }

    static func mix(_ a: Garment, _ b: Garment, _ k: Double) -> Garment {
      Garment(
        x: a.x + (b.x - a.x) * k, y: a.y + (b.y - a.y) * k, turn: a.turn + (b.turn - a.turn) * k,
        opacity: a.opacity + (b.opacity - a.opacity) * k, flat: a.flat + (b.flat - a.flat) * k)
    }
  }

  /// One piece is drawn in up to three places: on the trunk or head, and on the left / right limb.
  ///
  /// Một món vẽ ở tối đa ba nơi: thân hoặc đầu, và tay / chân mỗi bên.
  public struct Fit: Sendable, Hashable {
    public var main = Garment()
    public var left = Garment()
    public var right = Garment()
    public init(main: Garment = Garment(), left: Garment = Garment(), right: Garment = Garment()) {
      self.main = main
      self.left = left
      self.right = right
    }
  }

  public struct Frame: Sendable, Hashable {
    public var worn: KoaFlags.Worn
    public var fits: [KoaFlags.Slot: Fit]
    public var pose: KoaWalk.Pose
    /// Đầu và mắt nhìn món đồ (`k` = 1, độ lớn nằm trong x, y).
    public var look: KoaMath.Gaze
    public var blink: Double
    /// Phần của màn mặc đồ so với nhịp đứng thường, 0 … 1: vào và ra đều êm.
    public var presence: Double
  }

  /// What can be heard or felt: cloth moving, and a piece settling on the body.
  ///
  /// Tiếng / rung: vải sột soạt lúc món đồ đi, và lúc nó yên chỗ.
  public struct Cue: Sendable, Hashable {
    public enum Kind: Sendable, Hashable { case cloth, land, hop }
    public var kind: Kind
    public var at: Double
  }

  struct Track: Sendable, Hashable {
    var slot: KoaFlags.Slot
    var id: String
    var on: Bool
    var start: Double
    var from: Fit

    var travel: Double { KoaDressing.travel(slot, on: on) }
    /// Lúc món đồ yên chỗ (hay rời hẳn người).
    var landed: Double { start + KoaDressing.lead(on) + travel }
    var end: Double { landed + (on ? 420 : 160) }
  }

  private(set) var target: KoaFlags.Worn
  private(set) var tracks: [Track] = []
  /// Tư thế dở dang của lượt trước, tan dần khi đổi ý giữa chừng.
  private var carry = Body.zero
  private var began: Double
  /// Cú nhún vui sau khi mua.
  private var cheerAt: Double?

  public init(worn: KoaFlags.Worn, at ms: Double) {
    target = worn
    began = ms
  }

  // MARK: - Đổi đồ

  /// Mặc từ dưới lên: quần, giày, áo, đồ đeo lưng, cổ tay, mặt, nón.
  static let order: [KoaFlags.Slot] = [.bottom, .shoes, .top, .back, .hand, .face, .head]

  /// Change what Koa wears. Pieces that are staying, or already on their way, are left alone.
  ///
  /// Đổi bộ đồ. Món giữ nguyên hay đang được mặc dở thì để yên.
  public mutating func change(to worn: KoaFlags.Worn, at ms: Double) {
    guard worn != target else { return }
    let now = frame(at: ms)
    if ms >= end { began = ms }
    var kept: [Track] = [], offs: [Track] = [], ons: [Track] = []
    for slot in Self.order {
      let own = tracks.filter { $0.slot == slot && $0.end > ms }
      let to = worn[slot]
      if to == target[slot] {
        kept += own
        continue
      }
      let fit = now.fits[slot] ?? Fit()
      if let shown = now.worn[slot] {
        if shown == to {
          ons.append(Track(slot: slot, id: shown, on: true, start: ms, from: fit))
          continue
        }
        offs.append(Track(slot: slot, id: shown, on: false, start: ms, from: fit))
      }
      if let to { ons.append(Track(slot: slot, id: to, on: true, start: ms, from: Self.entry(slot))) }
    }
    for i in offs.indices { offs[i].start = ms + Double(i) * 60 }
    // món mới bắt đầu ngay khi món cũ vừa rời khỏi người; nhiều món thì gối nhau
    let first = ms + (offs.isEmpty ? 0 : 240)
    for i in ons.indices { ons[i].start = first + Double(i) * 280 }
    carry = now.body - Self.body(kept, at: ms)
    carryAt = ms
    tracks = kept + offs + ons
    target = worn
  }

  private var carryAt = -1.0e9

  /// A happy little double hop, after buying.
  ///
  /// Hai cú nhún vui, sau khi mua xong.
  public mutating func cheer(at ms: Double) {
    if ms >= end { began = ms }
    cheerAt = max(ms, tracks.map(\.landed).max() ?? ms)
  }

  public var end: Double {
    max(tracks.map(\.end).max() ?? -1.0e9, hop.map { $0 + Self.hopEnd } ?? -1.0e9, cheerAt.map { $0 + Self.hopTime + Self.hopEnd } ?? -1.0e9)
  }

  public var cues: [Cue] {
    var out: [Cue] = []
    for t in tracks {
      out.append(Cue(kind: .cloth, at: t.start + Self.lead(t.on)))
      if t.on { out.append(Cue(kind: .land, at: t.landed)) }
    }
    if let hop { out.append(Cue(kind: .hop, at: hop)) }
    if let cheerAt { out += [Cue(kind: .hop, at: cheerAt), Cue(kind: .hop, at: cheerAt + Self.hopTime)] }
    return out.sorted { $0.at < $1.at }
  }

  /// Món cuối cùng yên chỗ thì Koa nhún một cái cho bạn xem. Chỉ tháo thì không.
  private var hop: Double? {
    guard cheerAt == nil, let last = tracks.filter(\.on).map(\.landed).max() else { return nil }
    return last + 180
  }

  // MARK: - Khung hình

  public func frame(at ms: Double) -> Frame {
    var worn = target
    var fits: [KoaFlags.Slot: Fit] = [:]
    for slot in Self.order {
      let own = tracks.filter { $0.slot == slot }
      guard !own.isEmpty else { continue }
      if let on = own.last(where: \.on), ms >= on.start + Self.lead(true) || !own.contains(where: { !$0.on }) {
        worn[slot] = on.id
        if ms < on.end { fits[slot] = Self.fit(on, at: ms) }
      } else if let off = own.last(where: { !$0.on }) {
        if ms < off.landed {
          worn[slot] = off.id
          fits[slot] = Self.fit(off, at: ms)
        } else {
          worn[slot] = nil
        }
      }
    }
    let b = body(at: ms)
    var pose = KoaWalk.Pose()
    pose.bob = b[Body.bob]
    pose.left.lift = max(0, b[Body.liftL])
    pose.right.lift = max(0, b[Body.liftR])
    pose.left.tilt = b[Body.tiltL]
    pose.right.tilt = b[Body.tiltR]
    pose.sway = b[Body.sway]
    pose.shift = b[Body.shift]
    // còn ống tay trên tay thì chỉ dang, dưới ngưỡng lật tay (`KoaRender.armFlipDeg`), kẻo ống tay gãy góc
    let sleeved = worn[.top].map(KoaGesture.sleevedTops.contains) == true && (fits[.top]?.left.opacity ?? 1) > 0.02
    let most = sleeved ? Self.armMax : Self.armUp
    pose.armLeft = min(most, b[Body.arms] + b[Body.armL])
    pose.armRight = -min(most, b[Body.arms] + b[Body.armR])
    pose.flipRaisedArms = true
    pose.hugsShoulders = true
    pose.earLeft = b[Body.ears]
    pose.earRight = b[Body.ears]
    let inn = Ease.smooth((ms - began) / 160), out = 1 - Ease.smooth((ms - end + 220) / 220)
    return Frame(
      worn: worn, fits: fits, pose: pose,
      look: KoaMath.Gaze(x: max(-1, min(1, b[Body.lookX])), y: max(-1, min(1, b[Body.lookY])), k: 1),
      blink: max(0, min(1, b[Body.blink])), presence: max(0, min(inn, out)))
  }

  /// Tay dang / tay giơ lên để tròng áo (độ).
  static let armMax = 24.0
  static let armUp = 66.0

  private func body(at ms: Double) -> SIMD16<Double> {
    var b = Self.body(tracks, at: ms)
    b += carry * (1 - Ease.smooth((ms - carryAt) / 180))
    for at in [hop, cheerAt, cheerAt.map { $0 + Self.hopTime }].compactMap({ $0 }) {
      b += Self.hopping(ms - at, height: cheerAt == nil ? 8 : 13)
    }
    return b
  }

  /// Cách nhau giữa hai cú nhún, và lúc một cú nhún lắng hẳn.
  static let hopTime = 380.0
  static let hopEnd = 465.0

  /// Khuỵu nhẹ, bật lên, rơi xuống, lún một chút.
  private static func hopping(_ x: Double, height: Double) -> SIMD16<Double> {
    guard x > 0, x < hopEnd else { return .zero }
    var b = Body.zero
    let up = Ease.arc((x - 80) / 220) * height
    b[Body.bob] = up - 3.5 * Ease.arc(x / 100) - 3 * Ease.arc((x - 300) / 160)
    b[Body.liftL] = up
    b[Body.liftR] = up
    b[Body.arms] = 14 * Ease.arc((x - 50) / 330)
    b[Body.ears] = 6 * Ease.arc((x - 290) / 200)
    return b
  }

  // MARK: - Từng loại đồ

  static func lead(_ on: Bool) -> Double { on ? 130 : 50 }

  static func travel(_ slot: KoaFlags.Slot, on: Bool) -> Double {
    guard on else { return slot == .shoes ? 380 : slot == .head || slot == .hand ? 280 : 340 }
    return switch slot {
    case .head: 330
    case .face: 280
    case .top, .back: 420
    case .bottom: 460
    case .shoes: 620
    case .hand: 420
    }
  }

  /// Món đồ tới từ đâu.
  static func entry(_ slot: KoaFlags.Slot) -> Fit {
    func one(_ g: Garment) -> Fit { Fit(main: g, left: g, right: g) }
    return switch slot {
    case .head: one(Garment(y: -84, turn: 9, opacity: 0))
    case .face: one(Garment(y: -30, opacity: 0))
    // nấp sau đầu rồi trượt xuống; ống tay chui ra từ vai
    case .top, .back:
      Fit(main: Garment(y: -82, opacity: 0), left: Garment(x: 13, y: -26, opacity: 0), right: Garment(x: -13, y: -26, opacity: 0))
    case .bottom: one(Garment(y: 17, opacity: 0, flat: 1))
    case .shoes: Fit(left: Garment(x: -34, opacity: 0), right: Garment(x: 34, opacity: 0))
    case .hand: Fit(left: Garment(x: -15, y: 30, opacity: 0), right: Garment(x: 15, y: 30, opacity: 0))
    }
  }

  /// Món đồ đi đâu khi tháo: ngược đường vào, ngắn hơn.
  static func exit(_ slot: KoaFlags.Slot) -> Fit {
    switch slot {
    case .head: let g = Garment(x: 10, y: -58, turn: 16, opacity: 0); return Fit(main: g, left: g, right: g)
    default: return entry(slot)
    }
  }

  static func fit(_ t: Track, at ms: Double) -> Fit {
    let x = ms - t.start - lead(t.on)
    let u = max(0, min(1, x / t.travel))
    func leg(_ k: Double) -> Double { max(0, min(1, k)) }
    if t.on {
      func go(_ g: Garment, _ e: Double, _ show: Double) -> Garment {
        var r = Garment.mix(g, Garment(), e)
        r.opacity = g.opacity + (1 - g.opacity) * leg(show)
        return r
      }
      switch t.slot {
      case .head, .face:
        var main = go(t.from.main, u * u, u * 4)
        // nảy một cái khi chạm đầu
        let after = x - t.travel
        main.y -= (t.slot == .head ? 5 : 2) * Ease.arc(after / 170)
        main.turn -= 2.5 * Ease.arc(after / 170)
        return Fit(main: main, left: main, right: main)
      case .top, .back:
        let arm = leg((u - 0.54) / 0.44)
        return Fit(
          main: go(t.from.main, Ease.smooth(u), u * 12), left: go(t.from.left, Ease.smooth(arm), arm * 6),
          right: go(t.from.right, Ease.smooth(arm), arm * 6))
      case .bottom:
        // quần nằm chờ dưới sàn; Koa nhảy lên rồi rơi vào, quần được kéo lên cùng lúc
        let up = Ease.smooth(leg((u - 0.42) / 0.5))
        var g = go(t.from.main, up, u * 5)
        g.y += jump(x, travel: t.travel) * (1 - up)
        var limb = g
        limb.opacity = min(limb.opacity, max(t.from.left.opacity, leg((u - 0.78) / 0.08)))
        return Fit(main: g, left: limb, right: limb)
      case .shoes:
        let l = leg(u / 0.46), r = leg((u - 0.5) / 0.46)
        return Fit(left: go(t.from.left, Ease.smooth(l), l * 7), right: go(t.from.right, Ease.smooth(r), r * 7))
      case .hand:
        let l = leg(u / 0.7), r = leg((u - 0.3) / 0.7)
        return Fit(left: go(t.from.left, Ease.smooth(l), l * 4), right: go(t.from.right, Ease.smooth(r), r * 4))
      }
    }
    let to = exit(t.slot)
    func go(_ a: Garment, _ b: Garment, _ v: Double) -> Garment {
      var g = Garment.mix(a, b, v * v * (1.6 - 0.6 * v))
      g.opacity = a.opacity * (1 - leg((v - 0.45) / 0.55))
      return g
    }
    if t.slot == .shoes {
      return Fit(left: go(t.from.left, to.left, leg(u / 0.6)), right: go(t.from.right, to.right, leg((u - 0.4) / 0.6)))
    }
    switch t.slot {
    case .top, .back:
      // ống tay rút vào trước, rồi thân áo kéo lên khuất hẳn sau đầu: không mờ dần giữa bụng
      let sleeve = leg(u / 0.42), up = leg((u - 0.2) / 0.8)
      var main = Garment.mix(t.from.main, to.main, Ease.smooth(up))
      main.opacity = t.from.main.opacity * (1 - leg((up - 0.94) / 0.06))
      var l = Garment.mix(t.from.left, to.left, Ease.smooth(sleeve)), r = Garment.mix(t.from.right, to.right, Ease.smooth(sleeve))
      l.opacity = t.from.left.opacity * (1 - leg((sleeve - 0.7) / 0.3))
      r.opacity = t.from.right.opacity * (1 - leg((sleeve - 0.7) / 0.3))
      return Fit(main: main, left: l, right: r)
    case .bottom:
      // quần tụt xuống sàn, xẹp lại rồi mới biến mất; ống trên từng chân ẩn ngay cho khỏi chồng lớp
      let fall = leg(u / 0.62)
      var g = Garment.mix(t.from.main, to.main, fall * fall)
      g.opacity = t.from.main.opacity * (1 - leg((u - 0.76) / 0.24))
      g.y += 9 * Ease.arc((x + lead(false)) / (lead(false) + t.travel + 110)) * fall
      var limb = g
      limb.opacity = t.from.left.opacity * (1 - leg((u - 0.12) / 0.14))
      return Fit(main: g, left: limb, right: limb)
    default:
      return Fit(main: go(t.from.main, to.main, u), left: go(t.from.left, to.left, u), right: go(t.from.right, to.right, u))
    }
  }

  /// Độ cao của cú nhảy vào quần.
  private static func jump(_ x: Double, travel: Double) -> Double { 22 * Ease.arc(x / (travel * 0.86)) }

  /// Người Koa đáp lại món đồ. Nhiều món cùng lúc thì cộng lại.
  private static func body(_ tracks: [Track], at ms: Double) -> SIMD16<Double> {
    var b = Body.zero
    for t in tracks {
      let x = ms - t.start
      guard x > 0, ms < t.end else { continue }
      b += t.on ? putOn(t, x) : takeOff(t, x)
    }
    return b
  }

  private static func putOn(_ t: Track, _ x: Double) -> SIMD16<Double> {
    var b = Body.zero
    let go = x - lead(true), after = go - t.travel
    /// Nhìn món đồ từ lúc nó tới cho đến khi yên chỗ.
    func gaze(_ gx: Double, _ gy: Double) {
      let k = Ease.hold(x, 0, 120, lead(true) + t.travel - 40, lead(true) + t.travel + 160)
      b[Body.lookX] += gx * k
      b[Body.lookY] += gy * k
    }
    switch t.slot {
    case .head, .face:
      gaze(0, -0.95)
      // nón chạm đầu: người lún, tai cụp, mắt nhắm một thoáng, đầu gật xuống
      b[Body.bob] = -4.5 * Ease.arc(after / 150) + 1.5 * Ease.arc((after - 150) / 170)
      b[Body.ears] = -5 * Ease.hold(x, 0, 120, lead(true) + t.travel - 60, lead(true) + t.travel) + 13 * Ease.arc(after / 220)
      b[Body.blink] = Ease.arc((after + 30) / 150)
      b[Body.lookY] += 0.5 * Ease.arc((after - 20) / 260)
    case .top, .back:
      gaze(0, 0.45)
      // giơ hai tay cho áo tròng qua, hạ xuống đúng lúc luồn vào ống tay
      b[Body.arms] =
        armMax * Ease.hold(x, 0, 150, lead(true) + t.travel - 60, lead(true) + t.travel + 170)
        + (armUp - armMax) * Ease.hold(x, 10, 150, lead(true) + t.travel * 0.22, lead(true) + t.travel * 0.52)
      b[Body.bob] = 3 * Ease.arc(go / t.travel) - 3 * Ease.arc((after + 40) / 170)
      b[Body.blink] = Ease.arc((go - 60) / 180)
    case .bottom:
      gaze(0, 0.9)
      let up = jump(go, travel: t.travel)
      b[Body.bob] = up - 5 * Ease.arc(x / lead(true)) - 4.5 * Ease.arc((go - t.travel * 0.84) / 180)
      b[Body.liftL] = up
      b[Body.liftR] = up
      b[Body.tiltL] = 9 * Ease.arc(go / (t.travel * 0.86))
      b[Body.tiltR] = -9 * Ease.arc(go / (t.travel * 0.86))
      b[Body.arms] = 18 * Ease.arc(go / (t.travel * 0.95))
      b[Body.ears] = 9 * Ease.arc((go - t.travel * 0.8) / 220)
    case .shoes:
      let half = t.travel * 0.46, second = go - t.travel * 0.5
      let l = Ease.arc(go / half), r = Ease.arc(second / half)
      b[Body.liftL] = 11 * l
      b[Body.liftR] = 11 * r
      b[Body.tiltL] = -9 * l
      b[Body.tiltR] = 9 * r
      // dồn người sang chân đang đứng, tay giữ thăng bằng
      b[Body.sway] = 2.6 * (l - r)
      b[Body.shift] = 4 * (l - r)
      b[Body.armL] = 14 * l + 5 * r
      b[Body.armR] = 14 * r + 5 * l
      b[Body.bob] = -2.2 * (Ease.arc((go - half * 0.92) / 130) + Ease.arc((second - half * 0.92) / 130))
      gaze(-0.45 * l + 0.45 * r, 0.9)
    case .hand:
      let k = Ease.hold(x, 0, 150, lead(true) + t.travel, lead(true) + t.travel + 200)
      let l = Ease.arc(go / (t.travel * 0.8)), r = Ease.arc((go - t.travel * 0.3) / (t.travel * 0.8))
      b[Body.arms] = 13 * k
      b[Body.armL] = 8 * l
      b[Body.armR] = 8 * r
      gaze(-0.6 * l + 0.6 * r, 0.6)
      b[Body.bob] = -1.5 * Ease.arc((after + 20) / 150)
    }
    return b
  }

  private static func takeOff(_ t: Track, _ x: Double) -> SIMD16<Double> {
    var b = Body.zero
    let k = Ease.arc(x / (lead(false) + t.travel + 110))
    let go = x - lead(false)
    switch t.slot {
    case .head, .face:
      b[Body.lookY] = -0.8 * k
      b[Body.ears] = -7 * k
      b[Body.bob] = -2.5 * Ease.arc(x / 110) + 2 * k
    case .top, .back:
      b[Body.arms] = armMax * Ease.hold(x, 0, 110, lead(false) + t.travel, lead(false) + t.travel + 150)
        + (armUp - armMax) * Ease.hold(go, t.travel * 0.34, t.travel * 0.62, t.travel * 0.85, t.travel + 110)
      b[Body.bob] = 3 * k
      b[Body.blink] = Ease.arc((go - 40) / 170)
    case .bottom:
      b[Body.lookY] = 0.8 * k
      b[Body.bob] = 9 * k
      b[Body.liftL] = 9 * k
      b[Body.liftR] = 9 * k
      b[Body.arms] = 12 * k
    case .shoes:
      let l = Ease.arc(go / (t.travel * 0.6)), r = Ease.arc((go - t.travel * 0.4) / (t.travel * 0.6))
      b[Body.liftL] = 9 * l
      b[Body.liftR] = 9 * r
      b[Body.tiltL] = 10 * l
      b[Body.tiltR] = -10 * r
      b[Body.sway] = 2.2 * (l - r)
      b[Body.shift] = 3 * (l - r)
      b[Body.arms] = 8 * k
      b[Body.lookY] = 0.8 * k
    case .hand:
      b[Body.arms] = 16 * k
      b[Body.lookY] = 0.5 * k
    }
    return b
  }

  /// Chỗ của từng số trong véc-tơ tư thế.
  enum Body {
    static let zero = SIMD16<Double>(repeating: 0)
    static let bob = 0, liftL = 1, liftR = 2, tiltL = 3, tiltR = 4, sway = 5, shift = 6, arms = 7, armL = 8, armR = 9
    static let ears = 10, lookX = 11, lookY = 12, blink = 13
  }

  enum Ease {
    static func smooth(_ x: Double) -> Double {
      let v = max(0, min(1, x))
      return v * v * (3 - 2 * v)
    }

    /// 0 → 1 → 0 trong một nhịp, êm ở hai đầu.
    static func arc(_ x: Double) -> Double {
      guard x > 0, x < 1 else { return 0 }
      let s = sin(Double.pi * x)
      return s * (0.6 + 0.4 * s)
    }

    /// Lên từ `a` tới `b`, giữ, xuống từ `c` tới `d`.
    static func hold(_ x: Double, _ a: Double, _ b: Double, _ c: Double, _ d: Double) -> Double {
      smooth((x - a) / (b - a)) * (1 - smooth((x - c) / (d - c)))
    }
  }
}

extension KoaDressing.Frame {
  /// Tư thế của khung này, để lượt đổi ý sau nối tiếp cho êm.
  var body: SIMD16<Double> {
    typealias B = KoaDressing.Body
    var b = B.zero
    b[B.bob] = pose.bob
    b[B.liftL] = pose.left.lift
    b[B.liftR] = pose.right.lift
    b[B.tiltL] = pose.left.tilt
    b[B.tiltR] = pose.right.tilt
    b[B.sway] = pose.sway
    b[B.shift] = pose.shift
    b[B.armL] = pose.armLeft
    b[B.armR] = -pose.armRight
    b[B.ears] = pose.earLeft
    b[B.lookX] = look.x
    b[B.lookY] = look.y
    b[B.blink] = blink
    return b
  }
}
