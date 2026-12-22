import Foundation

/// Koa hops down from the podium and pulls the quest card up from behind its edge.
///
/// Pure function of time, like `KoaBedtime`: the app passes the elapsed seconds and gets one frame. Two hops with real
/// anticipation, air time and landing replace the old run (Kiệt 21/12/2026: running was removed from the whole app).
///
/// Cảnh Koa nhảy tới kéo thẻ nhiệm vụ (01/11, Kiệt; chạy → nhảy hai nhịp 21/12). Thuần theo thời gian: lấy đà, nhảy khỏi
/// bục, chạm sàn lún xuống, nhảy khuất sau mép thẻ, thò đầu lên TRƯỚC khi thẻ nhúc nhích, kéo hai nhịp (nhịp sau mạnh
/// hơn) và nảy qua đích một chút rồi lắng.
public enum KoaPull {
  // Koa tung tăng tới mép dưới, không lao vào máy (Kiệt 02/11): vật to dần về phía mắt làm người
  // ta giật mình, nên cỡ gần như giữ nguyên, nhịp chậm, mặt vui; mặt thách đểu để dành lúc thò đầu.
  public static let anticipate = 0.5
  public static let hopOff = 0.46
  /// Lún xuống trên sàn rồi lấy đà cho cú nhảy thứ hai.
  public static let land = 0.2
  public static let dive = 0.52
  public static let duck = 0.04
  public static let peek = 0.22
  public static let tugOne = 0.3
  public static let breath = 0.1
  public static let tugTwo = 0.32
  public static let settle = 0.3

  /// Chạm sàn sau cú nhảy khỏi bục; bật lên lần hai; khuất hẳn dưới mép màn.
  public static var touchdown: Double { anticipate + hopOff }
  public static var secondHop: Double { touchdown + land }
  public static var diveEnd: Double { secondHop + dive }
  public static var duckEnd: Double { diveEnd + duck }
  public static var peekEnd: Double { duckEnd + peek }
  public static var tugOneEnd: Double { peekEnd + tugOne }
  public static var tugTwoStart: Double { tugOneEnd + breath }
  public static var tugTwoEnd: Double { tugTwoStart + tugTwo }
  public static var end: Double { tugTwoEnd + settle }

  /// Một khung, đơn vị điểm trên màn.
  public struct Shot: Sendable, Hashable {
    /// Tâm đầu Koa.
    public var x: Double
    public var y: Double
    /// Cỡ hình (1 = rộng 240 điểm).
    public var scale: Double
    public var angle: Double
    public var stretchX: Double
    public var stretchY: Double
    /// Phần bảng đã lên, 1 = hết; nảy quá 1 một chút.
    public var panel: Double
    /// Tay đã bám mép bảng.
    public var hands: Bool
    public var expression: KoaFlags.Expression
    /// Dáng của rig khi lấy đà / đang bay; `nil` = dáng đứng.
    public var walk: KoaWalk.Pose?
  }

  static func ease(_ t: Double) -> Double {
    let u = min(1, max(0, t))
    return u * u * (3 - 2 * u)
  }

  /// Phần bảng đã lên ở giây `t`.
  public static func panel(at t: Double) -> Double {
    if t < peekEnd { return 0 }
    if t < tugOneEnd { return 0.5 * ease((t - peekEnd) / tugOne) }
    if t < tugTwoStart { return 0.5 - 0.025 * sin((t - tugOneEnd) / breath * .pi) }
    if t < tugTwoEnd { return 0.5 + 0.55 * ease((t - tugTwoStart) / tugTwo) }
    return 1 + 0.05 * (1 - ease((t - tugTwoEnd) / settle))
  }

  /// Tâm đầu Koa lúc chạm sàn (điểm trên màn): lệch sang phải bục rồi mới nhảy vòng về giữa.
  public static func landing(width: Double, height: Double) -> (x: Double, y: Double) { (width * 0.67, height * 0.66) }

  /// - Parameters:
  ///   - start: tâm đầu Koa trên sân khấu, cỡ hình lúc ấy.
  ///   - width, height: cỡ màn.
  ///   - panelHeight: chiều cao bảng khi mở hết.
  public static func shot(
    at t: Double, start: (x: Double, y: Double, scale: Double), width: Double, height: Double, panelHeight: Double
  ) -> Shot {
    let edge = height - panelHeight * panel(at: t)
    if t < anticipate {
      // tai vểnh, nhìn xuống thẻ, khuỵu xuống lấy đà, tay vung ra sau
      let c = ease(t / anticipate)
      return Shot(
        x: start.x - 4 * c, y: start.y + 7 * c, scale: start.scale, angle: -4 * c, stretchX: 1 + 0.08 * c,
        stretchY: 1 - 0.1 * c, panel: 0, hands: false, expression: .happy, walk: crouch(c))
    }
    let cx = width / 2, s = start.scale
    let floor = landing(width: width, height: height)
    if t < touchdown {
      // bung người rời bục theo đường cung, rướn dài rồi co chân lại trên đỉnh
      let p = (t - anticipate) / hopOff, c = sin(p * .pi)
      let stretch = 0.1 * sin(min(1, p * 1.6) * .pi)
      // phần khuỵu lấy đà còn lại, nhả hết trong một phần tư đầu cú nhảy (không giật khung lúc bật lên)
      let coil = 1 - ease(p * 4)
      return Shot(
        x: start.x - 4 * (1 - p) + (floor.x - start.x) * ease(p),
        y: start.y + 7 * (1 - p) + (floor.y - start.y) * p * p - 58 * c,
        scale: s * (1 + 0.04 * p), angle: 5 * c - 4 * coil, stretchX: 1 - stretch * 0.6 + 0.08 * coil,
        stretchY: 1 + stretch - 0.1 * coil,
        panel: 0, hands: false, expression: .happy, walk: leap(p, from: 0, to: 0.6, coil: coil))
    }
    if t < secondHop {
      // chạm sàn: lún xuống, xoay người về phía thẻ
      let p = (t - touchdown) / land, c = sin(p * .pi)
      return Shot(
        x: floor.x, y: floor.y + 9 * c, scale: s * 1.04, angle: 0, stretchX: 1 + 0.09 * c, stretchY: 1 - 0.12 * c,
        panel: 0, hands: false, expression: .happy, walk: crouch(c, turn: 0.6 - 1.1 * ease(p)))
    }
    if t < duckEnd {
      // nhảy vòng về giữa, khuất xuống dưới mép màn
      let p = min(1, (t - secondHop) / dive), c = sin(p * .pi)
      let stretch = 0.09 * sin(min(1, p * 1.6) * .pi)
      return Shot(
        x: floor.x + (cx - floor.x) * ease(p), y: floor.y + (height + 200 - floor.y) * p * p - 120 * c,
        scale: s * (1.04 + 0.12 * p), angle: -5 * c, stretchX: 1 - stretch * 0.6, stretchY: 1 + stretch,
        panel: 0, hands: false, expression: .happy, walk: leap(p, from: -0.5, to: -0.5))
    }
    // thò đầu lên mép bảng, chưa kéo; kéo thì đầu nhúi theo từng nhịp
    let up = ease((t - duckEnd) / peek)
    let scale = 0.8
    let rest = edge - 44
    var y = rest + (1 - up) * 90
    var angle = -5 * up
    var hop = 0.0
    if t >= peekEnd, t < tugOneEnd { hop = sin((t - peekEnd) / tugOne * .pi) }
    if t >= tugTwoStart, t < tugTwoEnd { hop = sin((t - tugTwoStart) / tugTwo * .pi) }
    y += 10 * hop
    angle += 7 * hop
    return Shot(
      x: width / 2, y: y, scale: scale, angle: angle, stretchX: 1 + 0.05 * hop, stretchY: 1 - 0.06 * hop,
      panel: panel(at: t), hands: t >= duckEnd + peek * 0.5, expression: .tease)
  }
}

extension KoaPull {
  // MARK: - Đóng thẻ (04/11, Kiệt: "đỡ cảm giác có 2 Koa cùng xuất hiện")
  //
  // Koa buông mép bảng, thụp xuống lấy đà, nhảy vòng về đúng chỗ của mình trên bục rồi đáp xuống;
  // bảng trượt xuống cùng lúc. Đúng lúc đáp, app đưa Koa của phòng ra thay ở cùng chỗ, cùng cỡ —
  // trên màn chỉ có một Koa.
  public static let letGo = 0.14
  public static let leapBack = 0.5
  public static let touchDown = 0.16
  public static var leaveEnd: Double { letGo + leapBack + touchDown }
  /// Không có Koa (Giảm chuyển động / Koa đang ngủ): bảng chỉ trượt xuống.
  public static let quietLeave = 0.3

  /// Phần bảng còn lên khi đang đóng: bắt đầu trượt khi Koa vừa buông tay.
  public static func panelLeaving(at t: Double, quiet: Bool = false) -> Double {
    quiet ? 1 - ease(t / quietLeave) : 1 - ease((t - letGo * 0.5) / 0.42)
  }

  /// Khung của cảnh đóng ở giây `t` (tính từ lúc đóng). `start`: tâm đầu và cỡ Koa trên bục.
  public static func leave(
    at t: Double, start: (x: Double, y: Double, scale: Double), width: Double, height: Double, panelHeight: Double
  ) -> Shot {
    let panel = panelLeaving(at: t)
    let from = (x: width / 2, y: height - panelHeight - 44, scale: 0.8)
    let turn = start.x < from.x ? -0.5 : 0.5
    if t < letGo {
      // buông tay, thụp xuống mép bảng lấy đà
      let c = ease(t / letGo)
      return Shot(
        x: from.x, y: from.y + 12 * c, scale: from.scale, angle: -3 * c, stretchX: 1 + 0.08 * c, stretchY: 1 - 0.1 * c,
        panel: panel, hands: false, expression: .happy, walk: crouch(c))
    }
    if t < letGo + leapBack {
      // bật lên theo đường cung về bục, nhỏ dần về đúng cỡ trên bục, rướn dài giữa không trung
      let p = (t - letGo) / leapBack, c = sin(p * .pi)
      let stretch = 0.1 * sin(min(1, p * 1.4) * .pi)
      let coil = 1 - ease(p * 4)
      return Shot(
        x: from.x + (start.x - from.x) * ease(p), y: from.y + 12 + (start.y - from.y - 12) * p - 110 * c,
        scale: from.scale + (start.scale - from.scale) * ease(p), angle: 6 * c * (turn < 0 ? -1 : 1) - 3 * coil,
        stretchX: 1 - stretch * 0.6 + 0.08 * coil, stretchY: 1 + stretch - 0.1 * coil, panel: panel, hands: false,
        expression: .happy, walk: leap(p, from: 0, to: turn, coil: coil))
    }
    // chạm bục: lún xuống rồi đứng lại, đúng chỗ Koa của phòng sẽ đứng
    let q = min(1, (t - letGo - leapBack) / touchDown), c = sin(q * .pi)
    return Shot(
      x: start.x, y: start.y + 6 * c, scale: start.scale, angle: 0, stretchX: 1 + 0.08 * c, stretchY: 1 - 0.1 * c,
      panel: panel, hands: false, expression: .happy, walk: crouch(0.6 * c, turn: turn * (1 - ease(q))))
  }
}

// MARK: - Dáng nhảy trên rig thật (`KoaWalk.Pose`)

extension KoaPull {
  /// Khuỵu lấy đà / lún khi chạm đất: tai vểnh, tay vung ra sau.
  static func crouch(_ c: Double, turn: Double = 0) -> KoaWalk.Pose {
    var p = KoaWalk.Pose()
    p.bob = -8 * c
    p.armLeft = 24 * c
    p.armRight = -24 * c
    p.earLeft = -7 * c
    p.earRight = -7 * c
    p.turn = turn
    p.weight = max(c, abs(turn))
    return p
  }

  /// Giữa cú nhảy: chân co, tay vung lên rồi hạ xuống đón đất; người xoay từ `from` sang `to`; `coil`: phần khuỵu lấy đà
  /// còn lại (1 = vẫn như `crouch(1)`).
  static func leap(_ p: Double, from: Double, to: Double, coil: Double = 0) -> KoaWalk.Pose {
    var o = KoaWalk.Pose()
    let c = sin(p * .pi)
    o.turn = from + (to - from) * ease(p * 2)
    o.left.lift = 16 * c
    o.right.lift = 10 * c
    o.left.x = 8 * o.turn * c
    o.right.x = -8 * o.turn * c
    o.bob = -8 * coil
    o.armLeft = 24 * coil - 40 * c
    o.armRight = 40 * c - 24 * coil
    o.earLeft = -7 * coil
    o.earRight = -7 * coil
    o.lean = 6 * o.turn * c
    o.earLag = 10 * sin((p - 0.15) * 2 * .pi) * c
    o.weight = 1
    return o
  }
}
