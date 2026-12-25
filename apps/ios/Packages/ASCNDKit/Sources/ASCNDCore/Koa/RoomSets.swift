import Foundation

/// Which drawing each backdrop uses for the parts of the room. `nil` means the shared one.
///
/// Nối `RoomScene` với tranh: lớp nền, đồ tặng kèm, vùng trời để vẽ thời tiết.
extension RoomScene {
  var stage: KoaPlatform { self == .cabin ? .trunk : .deck }
  var floor: RoomGround.Floor { self == .cabin ? .timber : .paver }
  var rug: RoomGround.Rug { self == .cabin ? .kilim : .turf }

  var board: RoomPanel.Ink {
    switch self {
    case .cabin:
      RoomPanel.Ink(plate: "#23282A", edge: "#A9764A", value: "#FBF6EA", title: "#FFC48A", text: "#D8D3C6", meter: "#FF9A52", track: "#3C4345", good: "#9BD7A4")
    case .rooftop:
      RoomPanel.Ink(plate: "#0F1426", edge: "#5B6A92", value: "#F2FBFF", title: "#8FE6F2", text: "#C2CEE2", meter: "#5AD7E8", track: "#28314F", good: "#8BE3A8")
    }
  }

  /// Một lớp của phòng khung dọc; `nil` = vẽ như phòng thành phố.
  func layer(_ id: String, _ o: StudioScene.Options, _ c: RoomLook.Theme, reach: Double) -> [KoaRender.Element]? {
    switch (self, id) {
    case (.cabin, "sky"): CabinRoom.sky(o, reach: reach)
    case (.cabin, "city"): CabinRoom.view(o, reach: reach)
    case (.cabin, "wall"): CabinRoom.wall(o, c, reach: reach)
    case (.cabin, "lamp") where o.decor["lamp"] == nil: CabinRoom.lamp(o, c)
    case (.rooftop, "sky"): RooftopRoom.sky(o, c, reach: reach)
    case (.rooftop, "city"): RooftopRoom.city(o, c, reach: reach)
    case (.rooftop, "wall"): RooftopRoom.wall(o, c, reach: reach)
    // hiên và sân thượng đều mở: không có hai tường bên
    case (_, "sides"): []
    case (.rooftop, "lamp") where o.decor["lamp"] == nil: RooftopRoom.lamp(o, c)
    default: nil
    }
  }

  /// The board the milestone frames are fixed to, bolted under the cross rail: these two rooms have no wall behind them.
  ///
  /// Tấm bảng đỡ ba khung mốc, bắt vào thanh ngang ở y 62…68. Chỗ chưa có khung thì có một móc đồng chờ sẵn.
  func mount(_ o: StudioScene.Options, empty: [KoaShelf.FrameKind]) -> [KoaRender.Element] {
    typealias B = KoaBedroom
    let l = o.light, x = 17.0, y = 69.0, w = 108.0, h = 49.0, wood = self == .cabin
    let face = wood ? (l ? "#B98A5C" : "#6B4930") : (l ? "#6D7590" : "#262B42"), edge = wood ? (l ? "#7A5434" : "#3A2618") : (l ? "#3F465E" : "#12152A"), iron = wood ? "#2B2320" : (l ? "#3F465E" : "#0F1226")
    var out: [KoaRender.Element] = [B.rect(x + 1, y + 4, w, h, "#000000", r: 3, opacity: l ? 0.16 : 0.34), B.rect(x, y, w, h, edge, r: 3), B.rect(x, y, w, h - 2.4, face, r: 3), B.rect(x + 2, y + 0.6, w - 4, 1.2, "#FFFFFF", r: 0.6, opacity: l ? 0.45 : 0.2)]
    if wood { out += [B.rect(x, y + 23, w, 1.2, "#000000", opacity: 0.3), B.line("M24 78H52M70 111H112M96 74H118M22 101H40", edge, width: 0.7, opacity: 0.55)] }
    for a in [30.0, 104] { out += [B.rect(a, 60, 8, 16, iron, r: 1.4), B.ellipse(a + 4, 65, 1.4, 1.4, "#FFFFFF", opacity: 0.4), B.ellipse(a + 4, 72.6, 1.4, 1.4, "#FFFFFF", opacity: 0.4)] }
    for kind in empty { let s = KoaShelf.frameSlot(kind); out += [B.ellipse(s.x + 13, s.y + 10, 2.2, 2.2, "#8F6A24"), B.ellipse(s.x + 12.5, s.y + 9.4, 1, 1, "#F2D27E")] }
    return out
  }

  /// Sunlight or moonlight on the floor, projected from the light drawn in the sky past the posts and the railing.
  ///
  /// Nắng (hay trăng) trên sàn, chiếu đúng từ mặt trời đang vẽ trên trời: mặt trời ở trước mặt nên bóng cột và lan can
  /// đổ về phía người xem và xoè ra, không xiên một chiều như nắng qua cửa sổ của phòng thành phố.
  func sunlight(_ o: StudioScene.Options, _ c: RoomLook.Theme, reach: Double) -> [KoaRender.Element] {
    let l = o.light, sun = self == .cabin ? CabinRoom.sun : l ? RooftopRoom.sun : RooftopRoom.moon
    // đêm sáng theo pha trăng (trăng non thì sàn không có vệt), trời xấu thì nắng nhạt (`Options.sun`)
    let bright = o.sun * (l ? 1 : RooftopRoom.lit(o))
    guard bright > 0.04 else { return [] }
    let horizon = 146.7, ground = self == .cabin ? CabinRoom.foot : 365.0, bottom = 800.0
    /// Bóng của điểm (x, h) đứng trên chân tường.
    func cast(_ x: Double, _ h: Double) -> (x: Double, y: Double) {
      let a = h - sun.y, b = ground - horizon, y = a - b < 1 ? bottom : min(bottom, (a * horizon - b * sun.y) / (a - b))
      return (sun.x + (x - sun.x) * (y - horizon) / b, y)
    }
    func quad(_ x0: Double, _ h0: Double, _ x1: Double, _ h1: Double, _ w: Double) -> String {
      let a = cast(x0 - w, h0), b = cast(x0 + w, h0), d = cast(x1 + w, h1), e = cast(x1 - w, h1)
      return "M\(a.x) \(a.y)L\(b.x) \(b.y)L\(d.x) \(d.y)L\(e.x) \(e.y)Z"
    }
    var lit = "", bars = ""
    /// Mảng sáng giữa hai cột, từ bóng của độ cao `low` tới bóng của độ cao `high`.
    func panel(_ x0: Double, _ x1: Double, _ low: Double, _ high: Double) {
      let a = cast(x0, low), b = cast(x1, low), d = cast(x1, high), e = cast(x0, high)
      lit += "M\(a.x) \(a.y)L\(b.x) \(b.y)L\(d.x) \(d.y)L\(e.x) \(e.y)Z"
    }
    let step = self == .cabin ? 191.0 : 204.0, post = self == .cabin ? 177.0 : 179.0, thick = self == .cabin ? 14.0 : 7.0
    let first = post - step * ((post + 60 + reach) / step).rounded(.up)
    for x in stride(from: first, to: 450 + reach, by: step) {
      // lò sưởi hay kệ che phần bên trái
      let from = x + thick == post - step + thick ? max(x + thick, 146) : x + thick, to = x + step
      if self == .cabin {
        panel(from, to, 350, 337)
        panel(from, to, 330, 200)
        for i in 0..<Int(step / 60) + 1 {
          let a = 191 + (x + thick - 191) / step * step + Double(i) * 60 - 0
          for (p, q) in [(a, a + 60), (a + 60, a)] where min(p, q) >= from - 4 && max(p, q) <= to + 6 { bars += quad(q, 330, p, 247, 2.4) }
        }
      } else {
        panel(from, to, 308, 180)
      }
    }
    return [
      KoaRender.Element("Defs", kids: [StudioTall.fade("sunFloor", l ? "#FFF3CF" : c.beam, l ? 0.5 : c.beamAlpha * 2.2, 0), StudioTall.fade("sunBars", l ? "#7A5434" : "#000000", l ? 0.2 : 0.2, 0)]),
      KoaBedroom.path(lit, "url(#sunFloor)", opacity: bright), KoaBedroom.path(bars, "url(#sunBars)", opacity: bright),
    ]
  }

  /// Đồ tặng kèm thay phần tử `i` của tranh gốc; `first` là phần tử mà hình được vẽ ở chỗ của nó.
  func spot(_ i: Int, _ o: StudioScene.Options) -> (first: Int, draw: [KoaRender.Element])? {
    if o.decor["shelf"] == nil, StudioScene.decorData.spots["shelf"]?.contains(i) == true {
      return (80, i == 80 ? (self == .cabin ? CabinRoom.shelf(o) : RooftopRoom.shelf(o)) : [])
    }
    guard o.decor["plants"] == nil, StudioScene.decorData.spots["plants"]?.contains(i) == true else { return nil }
    if i == 94 { return (94, self == .cabin ? CabinRoom.ball(o) : RooftopRoom.ball(o)) }
    guard i == StudioScene.plantIndex else { return (StudioScene.plantIndex, []) }
    let sway = o.plantSway == 0 ? 0 : StudioScene.leafAngle(4, t: abs(o.plantSway), side: o.plantSway > 0 ? 1 : -1)
    return (i, self == .cabin ? CabinRoom.plant(o, sway: sway * 0.7) : RooftopRoom.plant(o, sway: sway))
  }

  /// Where the app draws clouds, rain, snow and fog: the 162 × 311 weather picture placed at (`x`, `y`), scaled by `k`
  /// and cut to `clip`.
  public struct Pane: Sendable {
    public let x: Double, y: Double, k: Double
    public let clip: [(x: Double, y: Double)]
  }
  /// `falling`: mưa và tuyết (cỡ hạt gần đúng cỡ thật); không thì là mây và sương, trải một tấm lớn.
  public func panes(_ o: StudioScene.Options, reach: Double, falling: Bool) -> [Pane] {
    // cả hai nơi đều mở ra ngoài trời: một tấm lớn cho mây và sương, nhiều tấm nhỏ cho mưa và tuyết
    let left = -10 - reach, right = 400 + reach, floor = self == .cabin ? CabinRoom.foot : RooftopRoom.parapet
    func box(_ a: Double, _ b: Double) -> [(x: Double, y: Double)] { [(a, -190), (b, -190), (b, floor), (a, floor)] }
    guard falling else { return [Pane(x: left, y: -230, k: (right - left) / StudioTall.arch.w, clip: box(left, right))] }
    let n = ((right - left) / 260).rounded(.up), w = (right - left) / n, k = w / StudioTall.arch.w
    return (0..<Int(n)).map { i in let a = left + Double(i) * w; return Pane(x: a, y: floor - StudioTall.arch.h * k, k: k, clip: box(a, a + w)) }
  }

  /// Maps the bedroom's mountain view to the one behind the cabin's porch, as an affine transform.
  ///
  /// Từ toạ độ cảnh núi của phòng ngủ sang cảnh sau hiên nhà gỗ: a, b, c, d, tx, ty.
  public static let vista: [Double] = {
    let z = CabinRoom.zoom
    return [z, 0, 0, z, CabinRoom.summit - KoaVista.summit.x * z, CabinRoom.shore - 238 * z]
  }()
  /// The hearth fire of the cabin at time `t`, drawn behind the stone opening.
  ///
  /// Lửa trong lò của nhà gỗ; app vẽ lại mỗi khung, ảnh tĩnh đã có sẵn một khung.
  public static func fire(t: Double, light: Bool) -> [KoaRender.Element] { CabinRoom.fire(t: t, light: light) }
  /// The fire repeats exactly after this many seconds, so the app keeps one loop of ready-made frames.
  ///
  /// Vòng lặp của lửa: app tính sẵn một vòng rồi dùng lại.
  public static let fireLoop = CabinRoom.fireLoop
  /// The hull of the moored canoe (it never changes shape) and where the waves put it at time `t`.
  ///
  /// Thân xuồng không đổi hình nên app giữ sẵn, mỗi khung chỉ đổi phép dời `ride`.
  public static func hull(light: Bool) -> [KoaRender.Element] { CabinRoom.hull(light) }
  public static func ride(t: Double) -> CabinRoom.Ride { CabinRoom.ride(t) }
  /// Bóng trăng trên hồ: giữa vệt, mép nước xa.
  public static let glimmer = (x: CabinRoom.sun.x, y: CabinRoom.shore)

  /// The ASCND mark as printed on the rooftop billboard, centred on the origin; `posterFrame` is where the billboard is.
  ///
  /// Logo in trên biển quảng cáo của sân thượng, gốc ở giữa, và khung của biển.
  public static func posterMark() -> [KoaRender.Element] { [RooftopRoom.mark] }
  public static let posterFrame = RooftopRoom.poster
  /// Phần trăng sáng hôm nay, để vệt trăng trên hồ theo pha.
  public static func moonlight(_ o: StudioScene.Options) -> Double { RooftopRoom.lit(o) }

  /// Đường tàu trên cao của sân thượng, để app cho tàu chạy.
  public static let trainY = RooftopRoom.track
  /// Đèn báo trên nóc hai toà cao.
  public static let beacons = RooftopRoom.beacons
}

extension KoaPlatform.Draw {
  /// Khoanh gỗ nguyên khối: vân tuổi cây lệch tâm, vết nứt khô toả ra, vỏ cây quanh thành.
  func trunk() -> [KoaRender.Element] {
    let top = c("#E6C08E", "#B07C4E"), ring = c("#A8733F", "#6B4226"), bark = c("#7A5638", "#4A3020"), dark = c("#4E3420", "#2A1A10")
    var out: [KoaRender.Element] = [ground(432, 137, 31)]
    out += tier(y, rx, ry, 20, side: bark, top: bark)
    // vỏ: rãnh dọc dài ngắn không đều
    var ridges = ["", ""]
    for i in 0..<72 {
      let deg: Double = 2 + Double(i) * 2.45, a = KoaPlatform.at(deg), k = CabinRoom.noise(i, 7), h: Double = 7 + 12 * k
      let from: Double = i % 2 == 0 ? 1 : 20 - h
      ridges[i % 2] += "M\(n(a.x)) \(n(a.y + from))l\(n(k * 2 - 1)) \(n(h - 1))"
    }
    out += [KoaBedroom.line(ridges[0], dark, width: 1.8, opacity: 0.7), KoaBedroom.line(ridges[1], c("#B0885F", "#7A5638"), width: 1.2, opacity: 0.6)]
    out += [KoaBedroom.ellipse(x, y, rx * 0.955, ry * 0.945, top), band(0.955, 0.86, ring, opacity: 0.28)]
    // tâm cây lệch: vòng ngoài theo mép, vòng trong dồn về tâm
    for i in 0..<13 {
      let k: Double = 0.88 - Double(i) * 0.067, off: Double = 1 - k
      out.append(StudioTall.ring(x + 22 * off, y - 3.4 * off, rx * k, ry * k, ring, i % 4 == 0 ? 1.5 : 0.8, i % 4 == 0 ? 0.6 : 0.4))
    }
    var cracks: [KoaRender.Element] = []
    for (deg, from, to, w) in [(152.0, 0.2, 0.93, 2.2), (28, 0.42, 0.93, 1.5), (262, 0.35, 0.93, 1.3), (78, 0.66, 0.93, 1.2), (205, 0.6, 0.93, 1.0)] {
      let a = KoaPlatform.at(deg, from), m = KoaPlatform.at(deg + 2.5, (from + to) / 2), b = KoaPlatform.at(deg - 1, to)
      cracks.append(KoaBedroom.path("M\(n(a.x)) \(n(a.y))L\(n(m.x)) \(n(m.y - w * 0.3))L\(n(b.x + w)) \(n(b.y - w * 0.4))L\(n(b.x - w)) \(n(b.y + w * 0.5))L\(n(m.x)) \(n(m.y + w * 0.3))Z", dark, opacity: 0.7))
    }
    out += cracks
    out += [lit, sheen(light ? 0.1 : 0.04)]
    return out + bevel(y, rx, ry, c("#C79B6B", "#8A6442"), 0.8)
  }

  /// Bục thép ngoài trời: tám tấm chống trượt, một đường sáng chìm quanh mặt.
  func deck() -> [KoaRender.Element] {
    let body = c("#8C93A6", "#343A52"), face = c("#A9B0C1", "#454C68"), glow = c("#3FC2D6", "#6BE4F2")
    var out: [KoaRender.Element] = [ground(432, 137, 31)]
    let base = side(424, 126, 28.4, 11)
    out += [KoaBedroom.path(base, c("#4A5064", "#171B2C")), KoaBedroom.path(base, "url(#stageTurn)")]
    out += tier(y, rx, ry, 13, side: body, top: face)
    out += [arc(y + 7, rx, ry, glow, 5, opacity: light ? 0.16 : 0.24), arc(y + 7, rx, ry, glow, 1.6, opacity: light ? 0.8 : 0.95)]
    // hạt chống trượt: ô thoi nhỏ đều theo hàng, cắt trong mặt
    var grip = ""
    for r in 0..<13 {
      for i in 0..<34 {
        let px: Double = 62 + Double(i) * 8 + (r.isMultiple(of: 2) ? 0 : 4), py: Double = 384 + Double(r) * 4.7
        grip += r.isMultiple(of: 2) ? "M\(n(px)) \(n(py))l3 1" : "M\(n(px)) \(n(py + 1))l3 -1"
      }
    }
    out.append(onTop([KoaBedroom.line(grip, c("#FFFFFF", "#8A93B4"), width: 0.9, opacity: light ? 0.5 : 0.34)]))
    out += [ticks(0.3, 0.86, "#000000", every: 45, width: 1.1, opacity: 0.32), band(1, 0.9, body), band(0.885, 0.865, glow, opacity: light ? 0.75 : 0.9), band(0.3, 0.285, "#000000", opacity: 0.3)]
    for i in 0..<16 {
      let p = KoaPlatform.at(11.25 + 22.5 * Double(i), 0.945)
      out += [KoaBedroom.ellipse(p.x, p.y, 1.7, 0.75, "#000000", opacity: 0.4), KoaBedroom.ellipse(p.x, p.y + 0.3, 1.1, 0.4, "#FFFFFF", opacity: 0.3)]
    }
    out += [lit, sheen(light ? 0.12 : 0.06)]
    return out + bevel(y, rx, ry, c("#FFFFFF", "#A9B4D6"), 0.7)
  }
}
