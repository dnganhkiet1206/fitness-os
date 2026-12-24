import Foundation

/// The floor and the rug of the room: two separate things to buy, drawn so that any floor, any rug and any stage go together.
///
/// Sàn và thảm (Kiệt 23/12/2026: "sàn là 1 món riêng, thảm 1 món riêng", "tất cả thảm và sàn phải phù hợp với sân khấu").
/// Cách giữ cho hợp: vật liệu phòng tập thật, màu trầm ít sắc; sàn luôn tối hơn thảm hoặc thảm có viền sáng, nên bục
/// đen, trắng, gỗ hay đỏ gạch đều tách khỏi nền. Ánh sáng và bóng của phòng vẽ chung cho mọi mẫu.
public enum RoomGround {
  typealias Element = KoaRender.Element

  /// Hai chỗ mới của tab Đồ phòng, ngoài sáu chỗ của tranh gốc (`StudioScene.decorSpots`).
  public static let spots = ["floor", "rug"]

  public enum Floor: String, Sendable, CaseIterable { case smoke, herringbone, rubber, concrete }
  public enum Rug: String, Sendable, CaseIterable { case wool, jute, charcoal, none }

  public static func floor(_ o: StudioScene.Options) -> Floor { o.decor["floor"].flatMap(Floor.init) ?? .smoke }
  public static func rug(_ o: StudioScene.Options) -> Rug { o.decor["rug"].flatMap(Rug.init) ?? .wool }

  /// Màu tấm sàn bật lên khi sàn hỏng (`StudioBroken.plank`): cùng vật liệu với sàn đang dùng.
  public static func panel(_ o: StudioScene.Options) -> (face: String, edge: String, line: String) {
    switch (floor(o), o.light) {
    case (.smoke, false): ("#75604F", "#3C2E28", "#56443A")
    case (.smoke, true): ("#D9C2A5", "#9C8064", "#B99E80")
    case (.herringbone, false): ("#7E6A58", "#40332B", "#5E4D40")
    case (.herringbone, true): ("#DCC8AD", "#A08768", "#BFA686")
    case (.rubber, false): ("#3B3B40", "#1B1B1F", "#55555C")
    case (.rubber, true): ("#6E6F76", "#4A4B51", "#8B8C94")
    case (.concrete, false): ("#67645F", "#3B3936", "#7C7973")
    case (.concrete, true): ("#CFCBC4", "#9B978F", "#B4B0A8")
    }
  }

  /// What the camera sees from above while Koa skates on the stage (`KoaDustHighAngle`): the same materials as the room.
  ///
  /// Màu của phòng nhìn từ trên cao, lúc Koa trượt khăn trên bục: đúng sàn, thảm và sân khấu đang dùng.
  public struct Overhead: Sendable {
    public let wall: String, rail: String, floor: String, pale: String, seam: String, shelf: String, shelfEdge: String, accent: String, ball: String
    public let rug: (body: String, side: String, rim: String)?
  }
  public static func overhead(_ o: StudioScene.Options) -> Overhead {
    let c = RoomLook.theme(o), p = panel(o)
    return Overhead(
      wall: c.wall.1, rail: c.rail, floor: p.line, pale: p.face, seam: p.edge, shelf: c.sill, shelfEdge: c.gap,
      accent: "#F2763A", ball: o.light ? "#B9B3AC" : "#918B85", rug: rug(o) == .none ? nil : ink(o))
  }

  /// Sân khấu đang dùng, vẽ quanh (195, 412) với bán trục 137 × 31.
  public static func stage(_ o: StudioScene.Options) -> [KoaRender.Element] { KoaPlatform.tree(o) }

  // MARK: - Phối cảnh

  /// Điểm trên mặt sàn: `x` ngang (0 giữa phòng), `z` từ chân tường ra phía người xem. Phối cảnh thật: ô vuông gần thì
  /// to, xa thì dẹt, nên gạch và xương cá nằm đúng trên mặt sàn chứ không như hình dán.
  static func at(_ x: Double, _ z: Double) -> (Double, Double) {
    let s = 1 / (1 / 0.34 - z / 680)
    return (195 + x * s, 146.7 + 633.3 * s)
  }
  static func short(_ v: Double) -> String { String(format: "%.2f", v) }
  /// Tới mép dưới của tranh.
  static let near = 1290.0

  private static func quad(_ a: (Double, Double), _ b: (Double, Double), _ c: (Double, Double), _ d: (Double, Double)) -> String {
    func n(_ p: (Double, Double)) -> String { "\(short(p.0)) \(short(p.1))" }
    let p = [a, b, c, d].map { at($0.0, $0.1) }
    return "M\(n(p[0]))L\(n(p[1]))L\(n(p[2]))L\(n(p[3]))Z"
  }

  // MARK: - Sàn

  /// Vật liệu mặt sàn, chưa có ánh sáng.
  static func surface(_ o: StudioScene.Options, _ c: RoomLook.Theme, left: Double, wide: Double, reach: Double) -> [Element] {
    let half = 195 + reach + 60
    switch floor(o) {
    case .smoke: return planks(o, c, left: left, wide: wide, reach: reach)
    case .herringbone: return herringbone(o, half: half, left: left, wide: wide)
    case .rubber: return tiles(o, half: half, left: left, wide: wide, size: 190, base: o.light ? ("#7D7E85", "#5F6067") : ("#3A3A40", "#1E1E22"), seam: o.light ? "#45464C" : "#0F0F12", fleck: true)
    case .concrete: return tiles(o, half: half, left: left, wide: wide, size: 330, base: o.light ? ("#D8D4CD", "#B7B2A9") : ("#615E5A", "#34322F"), seam: o.light ? "#8F8A81" : "#1F1D1B", fleck: false)
    }
  }

  /// Ván dài chạy ra phía người xem.
  static func planks(_ o: StudioScene.Options, _ c: RoomLook.Theme, left: Double, wide: Double, reach: Double) -> [Element] {
    var out: [Element] = [
      Element("Defs", kids: [KoaBedroom.linear("tallFloor", [(0, c.floor.0), (1, c.floor.1)])]), KoaBedroom.rect(left, 360, wide, 420, "url(#tallFloor)"),
    ]
    // màn rộng thì cần thêm ván hai bên cho kín hàng sát tường
    let planks = (reach / 0.34 / 70).rounded(.up) * 70
    func onFloor(_ x: Double, _ v: Double) -> (Double, Double) {
      let top = 195 + (x - 195) * 0.34
      return (top + (x - top) * v, 362 + 418 * v)
    }
    for (i, x) in stride(from: -420.0 - planks, to: 820 + planks, by: 70).enumerated() {
      let a = onFloor(x, 0), b = onFloor(x, 1), c1 = onFloor(x + 70, 0), d = onFloor(x + 70, 1)
      // ván đậm nhạt xen nhau và mối nối so le: sàn gỗ thật, không phải mặt phẳng kẻ sọc
      if i % 3 != 0 {
        out.append(KoaBedroom.path("M\(a.0) \(a.1)L\(b.0) \(b.1)H\(d.0)L\(c1.0) \(c1.1)Z", i % 3 == 1 ? "#FFFFFF" : "#000000", opacity: i % 3 == 1 ? 0.04 : 0.06))
      }
      out.append(KoaBedroom.line("M\(a.0) \(a.1)L\(b.0) \(b.1)", c.plank, width: 1.2, opacity: 0.4))
      // mép vát bắt sáng và hai vân gỗ
      let e0 = onFloor(x + 1.6, 0), e1 = onFloor(x + 1.6, 1)
      out.append(KoaBedroom.line("M\(e0.0) \(e0.1)L\(e1.0) \(e1.1)", "#FFFFFF", width: 0.7, opacity: o.light ? 0.3 : 0.08))
      let grain: [Double] = [22 + Double(i % 3) * 5, 48 - Double(i % 2) * 6]
      for k in grain {
        let g0 = onFloor(x + k, 0), g1 = onFloor(x + k + 3, 0.5), g2 = onFloor(x + k, 1)
        out.append(KoaBedroom.line("M\(g0.0) \(g0.1)Q\(g1.0) \(g1.1) \(g2.0) \(g2.1)", c.plank, width: 0.7, opacity: 0.16))
      }
      let joints: [Double] = [0.12 + 0.07 * Double(i % 4), 0.42 + 0.1 * Double((i + 2) % 4)]
      for v in joints {
        let p = onFloor(x, v), q = onFloor(x + 70, v)
        out.append(KoaBedroom.line("M\(p.0) \(p.1)H\(q.0)", c.plank, width: 1, opacity: 0.34))
      }
    }
    return out
  }

  /// Gỗ xương cá: cột ván chéo đối nhau. Ba sắc gỗ, mỗi sắc một nét vẽ.
  static func herringbone(_ o: StudioScene.Options, half: Double, left: Double, wide: Double) -> [Element] {
    let tones: [String] = o.light ? ["#E0CDB3", "#D6C0A3", "#CBB394"] : ["#7D6959", "#6F5C4E", "#625145"]
    let seam = o.light ? "#8D7355" : "#2A201B", w = 118.0, h = 46.0, rise = 92.0
    var paths = ["", "", ""]
    let columns = Int((half / 0.34 / w).rounded(.up))
    for col in -columns..<columns {
      let x0 = Double(col) * w, up = col.isMultiple(of: 2) ? 0.0 : rise, down = rise - up
      var row = -3
      while Double(row) * h < near {
        let z = Double(row) * h
        let zs = [z + up, z + down, z + down + h, z + up + h].map { min(max($0, 0), near) }
        let seen = at(x0, zs.max()!).0 < 195 + half + 30 && at(x0 + w, zs.max()!).0 > 195 - half - 30
        if seen, zs[2] - zs[1] + zs[3] - zs[0] > 0.1 {
          let tone = ((row * 5 + col * 7) % 3 + 3) % 3
          paths[tone] += quad((x0, zs[0]), (x0 + w, zs[1]), (x0 + w, zs[2]), (x0, zs[3]))
        }
        row += 1
      }
    }
    var out = [KoaBedroom.rect(left, 360, wide, 420, tones[1])]
    for (i, d) in paths.enumerated() where !d.isEmpty {
      out.append(Element("Path", ["d": .string(d), "fill": .string(tones[i]), "stroke": .string(seam), "strokeWidth": .number(0.7), "strokeOpacity": .number(0.55)]))
    }
    return out + [Element("Defs", kids: [StudioTall.fade("groundNear", "#000000", 0, o.light ? 0.1 : 0.42)]), KoaBedroom.rect(left, 420, wide, 360, "url(#groundNear)")]
  }

  /// Tấm vuông lớn: cao su phòng tạ (có hạt) hay bê tông mài (có vệt loang và ánh bóng).
  static func tiles(
    _ o: StudioScene.Options, half: Double, left: Double, wide: Double, size: Double, base: (String, String), seam: String, fleck: Bool
  ) -> [Element] {
    var out: [Element] = [
      Element("Defs", kids: [KoaBedroom.linear("tallFloor", [(0, base.0), (1, base.1)])]), KoaBedroom.rect(left, 360, wide, 420, "url(#tallFloor)"),
    ]
    let n = Int((half / 0.34 / size).rounded(.up)), rows = Int((near / size).rounded(.up))
    var pale = "", dark = "", lines = "", lit = ""
    func add(_ p: (Double, Double), _ q: (Double, Double), into s: inout String) {
      s += "M\(short(p.0)) \(short(p.1))L\(short(q.0)) \(short(q.1))"
    }
    for col in -n...n {
      let x = (Double(col) - 0.5) * size
      add(at(x, 0), at(x, near), into: &lines)
      add(at(x + 3, 0), at(x + 3, near), into: &lit)
      for row in 0..<rows {
        let a = Double(row) * size, b = min(near, a + size), pick = ((col * 5 + row * 3) % 4 + 4) % 4
        if pick == 0 { pale += quad((x, a), (x + size, a), (x + size, b), (x, b)) }
        if pick == 2 { dark += quad((x, a), (x + size, a), (x + size, b), (x, b)) }
      }
    }
    for row in 1..<rows {
      let z = Double(row) * size, edge = half / 0.34
      add(at(-edge, z), at(edge, z), into: &lines)
      add(at(-edge, z + 5), at(edge, z + 5), into: &lit)
    }
    out += [KoaBedroom.path(pale, "#FFFFFF", opacity: 0.035), KoaBedroom.path(dark, "#000000", opacity: 0.06)]
    // hạt cao su / đốm đá mài: vị trí cố định, thưa dần về phía xa
    var grain = ["", ""]
    for i in 0..<(fleck ? 260 : 70) {
      let u = (Double(i) * 0.6180339887).truncatingRemainder(dividingBy: 1), v = (Double(i) * 0.7548776662).truncatingRemainder(dividingBy: 1)
      let x: Double = 195 - half + 2 * half * u, y: Double = 368 + 400 * v
      let near: Double = 0.7 + 1.1 * v, mix: Double = 1 + Double(i % 3) * 0.3
      let r: Double = (fleck ? 0.55 : 7) * near * mix
      let a = short(x - r), b = short(x + r), h = short(y), arc = "A\(short(r)) \(short(r * 0.42)) 0 1 0"
      grain[i % 2] += "M\(a) \(h)\(arc) \(b) \(h)\(arc) \(a) \(h)Z"
    }
    if fleck {
      out += [KoaBedroom.path(grain[0], "#FFFFFF", opacity: o.light ? 0.42 : 0.24), KoaBedroom.path(grain[1], o.light ? "#2F3036" : "#9A8F86", opacity: 0.32)]
    } else {
      out += [KoaBedroom.path(grain[0], "#FFFFFF", opacity: 0.03), KoaBedroom.path(grain[1], "#000000", opacity: 0.03)]
    }
    return out + [KoaBedroom.line(lit, "#FFFFFF", width: 0.7, opacity: o.light ? 0.34 : 0.08), KoaBedroom.line(lines, seam, width: fleck ? 1.3 : 1, opacity: 0.6)]
  }

  // MARK: - Thảm

  private static let cx = 195.0, cy = 445.0, rx = 198.0, ry = 63.0

  private static func ink(_ o: StudioScene.Options) -> (body: String, side: String, rim: String) {
    switch (rug(o), o.light) {
    case (.jute, false): ("#96805F", "#4F402D", "#C9B189")
    case (.jute, true): ("#CDB68F", "#96805D", "#EFE0C2")
    case (.charcoal, false): ("#56524E", "#2A2725", "#BDB6AC")
    case (.charcoal, true): ("#85807B", "#55514D", "#EBE7E1")
    case (_, false): ("#8B8178", "#4C4540", "#D8CDBF")
    case (_, true): ("#C9C0B4", "#938A7E", "#FBF7F0")
    }
  }

  static func mat(_ o: StudioScene.Options, shade: Double) -> [Element] {
    let kind = rug(o), light = o.light
    if kind == .none { return [] }
    let ink = ink(o)
    var out: [Element] = [
      KoaBedroom.ellipse(cx, cy + 6, rx + 5, ry + 3, "#000000", opacity: shade * 0.7),
      KoaBedroom.ellipse(cx, cy + 3, rx, ry, ink.side), KoaBedroom.ellipse(cx, cy, rx, ry, ink.body),
    ]
    func ring(_ k: Double, _ colour: String, _ width: Double, _ opacity: Double) -> Element { StudioTall.ring(cx, cy, rx * k, ry * k, colour, width, opacity) }
    switch kind {
    case .jute:
      // cói bện: vòng dây to nằm sát nhau, mỗi vòng một khe tối và nhịp bện
      for i in 0..<8 {
        let k = 0.965 - Double(i) * 0.043
        out += [ring(k, "#000000", 1.6, light ? 0.13 : 0.24), ring(k + 0.012, "#FFFFFF", 1, light ? 0.28 : 0.12)]
        var braid = ""
        let count = 96 - i * 4
        for j in 0..<count {
          let turn: Double = (Double(j) + Double(i % 2) * 0.5) / Double(count)
          let a: Double = turn * 2 * Double.pi, b: Double = a + 0.03
          let inner: Double = k + 0.018, outer: Double = k + 0.038
          let px: Double = cx + rx * inner * cos(a), py: Double = cy + ry * inner * sin(a)
          let qx: Double = cx + rx * outer * cos(b), qy: Double = cy + ry * outer * sin(b)
          braid += "M\(short(px)) \(short(py))L\(short(qx)) \(short(qy))"
        }
        out.append(KoaBedroom.line(braid, "#000000", width: 0.9, opacity: light ? 0.16 : 0.24))
      }
      out.append(ring(0.995, ink.rim, 1.4, 0.7))
    case .charcoal:
      // len than dệt sọc nổi, viền sáng để bục đen vẫn tách ra
      for i in 0..<12 { out.append(ring(0.93 - Double(i) * 0.026, i % 2 == 0 ? "#000000" : "#FFFFFF", 1.3, i % 2 == 0 ? 0.13 : 0.06)) }
      out += [ring(0.99, ink.rim, 2, 0.75), ring(0.955, ink.rim, 0.8, 0.4)]
    default:
      for i in 0..<9 { out.append(ring(0.93 - Double(i) * 0.034, i % 2 == 0 ? "#000000" : "#FFFFFF", 1.2, i % 2 == 0 ? 0.07 : 0.1)) }
      out += [ring(0.97, ink.rim, 1.6, 0.8), ring(0.997, "#FFFFFF", 0.8, light ? 0.6 : 0.22)]
    }
    return out
  }
}
