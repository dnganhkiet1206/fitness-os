import Foundation

/// The platform Koa stands on. A stage is one object: its own shape, its own material, its own light within a hand's width
/// of its edge. Walls, floor, rug, lamp and furniture never change with it.
///
/// Sân khấu của Koa (Kiệt 23/12/2026: "vẽ lại toàn bộ sân khấu … sân khấu không làm thay đổi màu của toàn bộ phòng").
/// Trước đây "Chủ đề" sơn lại cả căn phòng còn "Bục" chỉ đổi màu một cái đĩa; nay sáu sân khấu là sáu vật thể, mỗi cái
/// một chất liệu, có bản ngày và bản đêm. Mã món, giá và món đã mua giữ nguyên.
///
/// Phong cách (Kiệt 23/12): "đừng làm màu mè quá, tiêu chí fitness clean, không game". Vật liệu phòng tập thật, bề mặt
/// nhám; không chữ, không biểu tượng, không đèn trang trí. Ông thêm sau khi xem bản quá trơn: phải có điểm nhấn và chi
/// tiết. Nên mỗi sân có một điểm nhấn rõ, còn chi tiết nằm ở chất liệu và cách ghép: vát mép, lớp ván, vân, khía, khe.
///
/// Mặt trên của mọi sân khấu cùng một elip (`x`, `y`, `rx`, `ry`): bản đồ đi lại, vết nứt, vành đèn, bụi, bóng Koa dùng
/// chung, không cần sửa theo từng món.
public enum KoaPlatform: String, Sendable, Hashable, CaseIterable {
  case oak, rubber, marble, night, sunset, champion
  /// Sân khấu tặng kèm bối cảnh (`RoomScene`): không phải món trong tiệm.
  case trunk, deck

  /// Mã món trong tiệm; sân khấu gốc không phải mua.
  public var itemKey: String? {
    switch self {
    case .oak, .trunk, .deck: nil
    case .rubber: "decor_podium_rubber"
    case .marble: "decor_podium_marble"
    case .night: "stage_night"
    case .sunset: "stage_sunset"
    case .champion: "stage_champion"
    }
  }

  public init(itemKey: String?) { self = Self.allCases.first { $0.itemKey == itemKey } ?? .oak }

  /// The stage in use: one at a time, the dearest when an older version left several switched on.
  public static func active(equipped: Set<String>) -> KoaPlatform {
    let scene = RoomScene.active(equipped)
    let key = MascotShop.activeStageKey(equipped).flatMap { scene?.fits($0) == false ? nil : $0 }
    return key == nil ? scene?.stage ?? .oak : KoaPlatform(itemKey: key)
  }

  static let x = 195.0, y = 412.0, rx = 137.0, ry = 31.0
  static let squash: Double = 31.0 / 137.0

  typealias Element = KoaRender.Element

  /// Cây phần tử của sân khấu đang dùng, vẽ đè đúng chỗ bục của tranh gốc.
  static func tree(_ o: StudioScene.Options) -> [Element] {
    let d = Draw(light: o.light, energy: max(0, min(1, o.energy)))
    var out = d.shared
    switch o.stage {
    case .oak: out += d.oak()
    case .rubber: out += d.rubber()
    case .marble: out += d.marble()
    case .night: out += d.night()
    case .sunset: out += d.sunset()
    case .champion: out += d.champion()
    case .trunk: out += d.trunk()
    case .deck: out += d.deck()
    }
    if o.cast { out.append(KoaBedroom.ellipse(x, y + 3, 64, 13, "url(#stageCast)", opacity: 0.5)) }
    return out
  }

  // MARK: - Hình

  /// Một điểm trên vành của elip: 0° bên phải, 90° phía trước. `r` = 1 là đúng mép.
  static func at(_ deg: Double, _ r: Double = 1, y cy: Double = KoaPlatform.y, rx: Double = KoaPlatform.rx, ry: Double = KoaPlatform.ry)
    -> (x: Double, y: Double)
  {
    let a = deg * .pi / 180
    return (x + rx * r * cos(a), cy + ry * r * sin(a))
  }

  struct Draw {
    let light: Bool, energy: Double
    var x: Double { KoaPlatform.x }
    var y: Double { KoaPlatform.y }
    var rx: Double { KoaPlatform.rx }
    var ry: Double { KoaPlatform.ry }

    /// Màu bản ngày, bản đêm.
    func c(_ day: String, _ night: String) -> String { light ? day : night }
    func n(_ v: Double) -> String { String(format: "%.2f", v) }

    func fade(_ id: String, _ stops: [(Double, String, Double)], across: Bool = false) -> Element {
      Element(
        "LinearGradient",
        ["id": .string(id), "x1": .number(0), "y1": .number(0), "x2": .number(across ? 1 : 0), "y2": .number(across ? 0 : 1)],
        kids: stops.map { Element("Stop", ["offset": .number($0.0), "stopColor": .string($0.1), "stopOpacity": .number($0.2)]) })
    }

    /// Khối: hai bên tối dần, hơi sáng ở bên trái; ánh đèn trên mặt; bóng của Koa.
    var shared: [Element] {
      [
        Element(
          "Defs",
          kids: [
            fade("stageTurn", [(0, "#000000", 0.42), (0.2, "#000000", 0.04), (0.36, "#FFFFFF", 0.14), (0.56, "#000000", 0), (1, "#000000", 0.46)], across: true),
            fade("stageUnder", [(0, "#000000", 0.5), (0.45, "#000000", 0)]),
            KoaBedroom.glow("stageLight", c("#FFFFFF", "#FFE3B5"), light ? 0.38 : 0.3),
            KoaBedroom.glow("stageFloor", "#000000", light ? 0.34 : 0.6, from: 0.72),
            Element("RadialGradient", ["id": .string("stageCast")], kids: StudioScene.castStops.map {
              Element("Stop", ["offset": .number($0.at), "stopColor": .string(StudioScene.castColor(light: light)), "stopOpacity": .number($0.opacity)])
            }),
            Element("ClipPath", ["id": .string("stageTop")], kids: [KoaBedroom.ellipse(x, y, rx, ry, "#000000")]),
          ])
      ]
    }

    /// Thành trước của một khối tròn cao `h`.
    func side(_ cy: Double, _ rx: Double, _ ry: Double, _ h: Double) -> String {
      "M\(n(x - rx)) \(n(cy))A\(n(rx)) \(n(ry)) 0 0 0 \(n(x + rx)) \(n(cy))V\(n(cy + h))A\(n(rx)) \(n(ry)) 0 0 1 \(n(x - rx)) \(n(cy + h))Z"
    }

    /// Một tầng: thành trước có khối, rồi mặt trên.
    func tier(_ cy: Double, _ rx: Double, _ ry: Double, _ h: Double, side s: String, top: String) -> [Element] {
      let p = side(cy, rx, ry, h)
      return [KoaBedroom.path(p, s), KoaBedroom.path(p, "url(#stageTurn)"), KoaBedroom.ellipse(x, cy, rx, ry, top)]
    }

    /// Cung trước (`front`) hay cung sau của một vành.
    func arc(_ cy: Double, _ rx: Double, _ ry: Double, _ colour: String, _ w: Double, front: Bool = true, opacity: Double = 1) -> Element {
      KoaBedroom.line("M\(n(x - rx)) \(n(cy))A\(n(rx)) \(n(ry)) 0 0 \(front ? 0 : 1) \(n(x + rx)) \(n(cy))", colour, width: w, opacity: opacity)
    }

    /// Vành phẳng khảm vào mặt: dày theo phối cảnh, trước dày hơn sau.
    func band(_ outer: Double, _ inner: Double, _ colour: String, opacity: Double = 1) -> Element {
      func loop(_ r: Double, _ sweep: Int) -> String {
        let a = KoaPlatform.at(180, r), b = KoaPlatform.at(0, r)
        return "M\(n(a.x)) \(n(a.y))A\(n(rx * r)) \(n(ry * r)) 0 0 \(sweep) \(n(b.x)) \(n(b.y))A\(n(rx * r)) \(n(ry * r)) 0 0 \(sweep) \(n(a.x)) \(n(a.y))Z"
      }
      return KoaBedroom.path(loop(outer, 1) + loop(inner, 0), colour, opacity: opacity)
    }

    /// Bóng tiếp xúc trên thảm quanh chân sân khấu.
    func ground(_ cy: Double, _ rx: Double, _ ry: Double) -> Element {
      KoaBedroom.ellipse(x, cy + 4, rx * 1.13, ry * 1.2, "url(#stageFloor)")
    }

    /// Ánh đèn treo rơi lên giữa mặt.
    var lit: Element { KoaBedroom.ellipse(x, y - 1, rx * 0.86, ry * 0.86, "url(#stageLight)") }

    /// Mép vát: một nét sáng ở cạnh, một dải nhạt ngay dưới.
    func bevel(_ cy: Double, _ rx: Double, _ ry: Double, _ colour: String, _ opacity: Double) -> [Element] {
      [arc(cy + 1.5, rx, ry, colour, 2, opacity: opacity * 0.4), arc(cy, rx, ry, colour, 0.9, opacity: opacity)]
    }

    /// Khía dọc quanh thành trước, chia đều theo góc nên dày dần về hai bên như vật tròn thật.
    func flutes(_ cy: Double, _ rx: Double, _ ry: Double, _ h: Double, _ colour: String, every step: Double, width: Double, opacity: Double) -> Element {
      var d = ""
      for deg in stride(from: step, to: 180, by: step) {
        let a = KoaPlatform.at(deg, y: cy, rx: rx, ry: ry)
        d += "M\(n(a.x)) \(n(a.y))V\(n(a.y + h))"
      }
      return KoaBedroom.line(d, colour, width: width, opacity: opacity)
    }

    /// Vạch ngắn hướng tâm quanh mặt.
    func ticks(_ inner: Double, _ outer: Double, _ colour: String, every step: Double, width: Double, opacity: Double) -> Element {
      var d = ""
      for deg in stride(from: 0, to: 360, by: step) {
        let a = KoaPlatform.at(deg, inner), b = KoaPlatform.at(deg, outer)
        d += "M\(n(a.x)) \(n(a.y))L\(n(b.x)) \(n(b.y))"
      }
      return KoaBedroom.line(d, colour, width: width, opacity: opacity)
    }

    /// Ánh cửa sổ phản trên mặt bóng: hai dải chéo rất nhạt.
    func sheen(_ opacity: Double) -> Element {
      onTop([
        KoaBedroom.path("M236 378H268L214 446H182Z", "#FFFFFF", opacity: opacity), KoaBedroom.path("M276 378H285L231 446H222Z", "#FFFFFF", opacity: opacity * 0.8),
      ])
    }

    func onTop(_ kids: [Element]) -> Element { Element("G", ["clipPath": .string("url(#stageTop)")], kids: kids) }

    /// Hạt cao su rải đều: hai số vô tỉ cho các hạt không thành hàng.
    func flecks(_ count: Int, _ colours: [String], opacity: Double) -> Element {
      onTop(
        (0..<count).map { i in
          let px = 60 + 270 * (Double(i) * 0.754877666).truncatingRemainder(dividingBy: 1)
          let py = 382 + 60 * (Double(i) * 0.569840291).truncatingRemainder(dividingBy: 1)
          return KoaBedroom.ellipse(px, py, 0.8, 0.42, colours[i % colours.count], opacity: opacity)
        })
    }

    // MARK: - Sáu sân

    /// Gốc: sàn gỗ sồi. Ván so le có vân, một vành óc chó khảm, thành ghép nhiều lớp; khe sáng ấm giữa mặt và chân.
    func oak() -> [Element] {
      let seam = c("#9A6A3A", "#54331E"), grain = c("#B98650", "#7F5130"), walnut = c("#6E452A", "#42271A")
      let base = side(423, 124, 28, 13)
      var out: [Element] = [ground(434, 128, 29), KoaBedroom.path(base, c("#4A382C", "#1F1613")), KoaBedroom.path(base, "url(#stageTurn)")]
      out.append(flutes(423, 124, 28, 13, "#000000", every: 5, width: 1.1, opacity: 0.28))
      out += [arc(430.4, 123, 28.4, c("#FFE2AE", "#FFBE6E"), 5, opacity: 0.2 + 0.2 * energy), arc(429.6, 123, 28.4, c("#FFF3D6", "#FFD79C"), 1.5, opacity: 0.95)]
      out += tier(y, rx, ry, 13, side: c("#CB9B64", "#85532F"), top: c("#E3BA84", "#A9744A"))
      for (dy, w) in [(4.4, 0.9), (7.6, 0.9), (10.6, 0.9)] { out.append(arc(y + dy, rx, ry, seam, w, opacity: 0.42)) }
      var wood: [Element] = []
      for i in 0..<14 {
        let u = Double(i - 7), a: Double = x + u * 20, b: Double = x + u * 25
        func across(_ v: Double, _ k: Double) -> Double {  // điểm trên ván: v dọc, k ngang
          let t = (v - 380) / 64
          return a + (b - a) * t + k * (20 + 5 * t)
        }
        wood.append(
          KoaBedroom.path("M\(n(a)) 380H\(n(a + 20))L\(n(b + 25)) 444H\(n(b))Z", i % 2 == 0 ? "#FFFFFF" : "#4A2410", opacity: [0.1, 0.05, 0.03, 0.1, 0.06][i % 5]))
        let k1 = 0.28 + 0.1 * Double(i % 3), k2 = 0.7 - 0.08 * Double(i % 2)
        for k in [k1, k2] {
          wood.append(
            KoaBedroom.line(
              "M\(n(across(380, k))) 380C\(n(across(400, k + 0.1))) 400 \(n(across(420, k - 0.1))) 420 \(n(across(444, k))) 444", grain, width: 0.7, opacity: 0.5))
        }
        wood.append(KoaBedroom.line("M\(n(a)) 380L\(n(b)) 444", seam, width: 1, opacity: 0.6))
        let v: Double = 386 + Double((i * 23) % 50)
        wood.append(KoaBedroom.line("M\(n(across(v, 0))) \(n(v))H\(n(across(v, 1)))", seam, width: 1, opacity: 0.6))
      }
      out += [onTop(wood), band(0.93, 0.885, walnut), lit, sheen(light ? 0.12 : 0.05)]
      out += bevel(y, rx, ry, c("#FFF3DC", "#F0C08C"), 0.85)
      return out
    }

    /// Sàn tạ: một đĩa tạ bumper nằm phẳng. Vành cao su khía, vạch cam, moay-ơ thép.
    func rubber() -> [Element] {
      let body = c("#3A3D44", "#24262C"), rim = c("#4A4E57", "#31343B"), steel = c("#C9CED6", "#9AA0AB"), accent = c("#F07A3C", "#EC7434")
      var out: [Element] = [ground(432, 137, 31)]
      out += tier(y, rx, ry, 19, side: c("#33363D", "#1D1F24"), top: rim)
      // thành: hai gờ cao su ôm một rãnh khía
      out += [
        KoaBedroom.path(side(y + 6, rx, ry, 7), "#000000", opacity: 0.34), flutes(y + 6.4, rx, ry, 6.2, c("#6A6F7A", "#4C5059"), every: 2.5, width: 0.9, opacity: 0.75),
        arc(y + 5.8, rx, ry, "#FFFFFF", 0.7, opacity: 0.16), arc(y + 13.2, rx, ry, "#FFFFFF", 0.7, opacity: 0.2),
      ]
      out += [
        ticks(0.925, 0.97, "#000000", every: 4, width: 1, opacity: 0.4), band(0.9, 0.875, "#000000", opacity: 0.55),
        KoaBedroom.ellipse(x, y + 0.6, rx * 0.875, ry * 0.875, body), band(0.82, 0.785, accent), band(0.76, 0.75, "#000000", opacity: 0.3),
        band(0.5, 0.49, "#000000", opacity: 0.5), KoaBedroom.ellipse(x, y, rx * 0.49, ry * 0.49, steel),
        band(0.47, 0.46, "#000000", opacity: 0.18), KoaBedroom.ellipse(x, y + 0.5, rx * 0.4, ry * 0.4, c("#4E525B", "#34373E")), band(0.4, 0.388, "#000000", opacity: 0.4),
      ]
      // sáu ốc chìm trên moay-ơ
      for i in 0..<6 {
        let p = KoaPlatform.at(30 + 60 * Double(i), 0.435)
        out += [KoaBedroom.ellipse(p.x, p.y, 2.2, 1, "#000000", opacity: 0.5), KoaBedroom.ellipse(p.x, p.y + 0.3, 1.5, 0.6, "#FFFFFF", opacity: 0.35)]
      }
      out += [lit, sheen(light ? 0.09 : 0.05)]
      out += bevel(y, rx, ry, "#FFFFFF", 0.45)
      return out
    }

    /// Đá trắng: hai bậc, vân xám tự nhiên, một chỉ đồng dưới bậc trên, mặt bóng.
    func marble() -> [Element] {
      let top = c("#F8F6F3", "#D2CDCB"), riser = c("#DEDAD5", "#9C9694"), vein = c("#8F8984", "#6F6866"), brass = c("#C79B4E", "#D2A557")
      func veins(_ paths: [(String, Double)]) -> [Element] {
        paths.flatMap { d, w in [KoaBedroom.line(d, vein, width: w * 5, opacity: 0.09), KoaBedroom.line(d, vein, width: w, opacity: 0.55)] }
      }
      let face = veins([
        ("M56 408C92 398 112 412 146 404S204 388 236 392S300 402 336 394", 1), ("M146 404C158 412 160 422 182 430S206 440 214 446", 0.7),
        ("M236 392C250 384 262 384 274 379", 0.6), ("M232 444C246 432 270 430 284 422S318 414 330 418", 0.9), ("M284 422C282 414 290 408 300 406", 0.5),
        ("M84 432C98 426 112 428 126 424", 0.6),
      ])
      let edge = veins([("M88 444C92 448 90 452 94 458", 0.7), ("M262 454C266 458 264 462 268 468", 0.7), ("M150 452C148 458 152 462 150 468", 0.6)])
      // từng bước một: cộng nhiều mảng trong một biểu thức thì trình biên dịch trên CI không xử lý kịp
      let shade: Double = light ? 0.12 : 0.26
      var out: [Element] = [ground(434, 156, 35)]
      out += tier(425, 156, 35, 10, side: riser, top: top)
      out.append(KoaBedroom.ellipse(x, 426.6, 144, 32.6, "#000000", opacity: shade))
      out += edge
      out += bevel(425, 156, 35, "#FFFFFF", light ? 1 : 0.5)
      out += tier(y, rx, ry, 13, side: riser, top: top)
      out.append(arc(y + 11.4, rx, ry, brass, 2.2))
      out.append(onTop(face))
      out.append(lit)
      out.append(sheen(light ? 0.5 : 0.1))
      out += bevel(y, rx, ry, "#FFFFFF", light ? 1 : 0.55)
      return out
    }

    /// Đêm: đen xanh nhám, thành khía mảnh; điểm nhấn là vòng LED chìm trên mặt và khe sáng dưới mép.
    func night() -> [Element] {
      let led = c("#DCE9FF", "#CFE3FF"), base = side(424, 122, 27.6, 12)
      var out: [Element] = [ground(434, 130, 30), KoaBedroom.path(base, c("#232936", "#0F131A")), KoaBedroom.path(base, "url(#stageTurn)")]
      out += [arc(431, 121, 28, led, 6, opacity: 0.16 + 0.22 * energy), arc(430.2, 121, 28, "#F4F8FF", 1.5, opacity: 0.95)]
      out += tier(y, rx, ry, 13, side: c("#363F50", "#1C2330"), top: c("#434D60", "#262E3C"))
      out += [flutes(y + 3.4, rx, ry, 7, "#000000", every: 2.5, width: 1, opacity: 0.32), arc(y + 3, rx, ry, "#FFFFFF", 0.6, opacity: 0.16)]
      out += [
        band(0.95, 0.94, "#000000", opacity: 0.35), band(0.87, 0.77, led, opacity: 0.1 + 0.12 * energy), band(0.832, 0.808, "#F4F8FF", opacity: 0.95),
        band(0.56, 0.55, "#FFFFFF", opacity: 0.1), ticks(0.9, 0.925, "#FFFFFF", every: 15, width: 0.9, opacity: 0.3),
      ]
      out += [lit, sheen(light ? 0.08 : 0.045)]
      out += bevel(y, rx, ry, "#FFFFFF", light ? 0.45 : 0.3)
      return out
    }

    /// Hoàng hôn: một khoanh đường chạy. Hạt cao su đất nung, ba vạch làn, vạch xuất phát; thành lộ lớp nhựa đường.
    func sunset() -> [Element] {
      let paint = c("#FFF8F0", "#F0DDCF"), clay = c("#C9643C", "#954A30"), asphalt = c("#3D3937", "#1E1B1A")
      var out: [Element] = [ground(432, 137, 31)]
      out += tier(y, rx, ry, 18, side: asphalt, top: clay)
      let layer = side(y, rx, ry, 6.5)
      out += [KoaBedroom.path(layer, c("#A84E2C", "#743824")), KoaBedroom.path(layer, "url(#stageTurn)"), arc(y + 6.5, rx, ry, "#000000", 0.9, opacity: 0.45)]
      // đá dăm trong lớp nhựa đường
      for i in 0..<60 {
        let p = KoaPlatform.at(3 + 174 * (Double(i) * 0.618034).truncatingRemainder(dividingBy: 1))
        out.append(KoaBedroom.ellipse(p.x, p.y + 9 + 7 * (Double(i) * 0.4142).truncatingRemainder(dividingBy: 1), 0.7, 0.55, "#FFFFFF", opacity: 0.16))
      }
      out.append(flecks(150, ["#FFFFFF", "#4A1A0C", "#4A1A0C"], opacity: 0.26))
      for (a, b) in [(0.945, 0.925), (0.765, 0.747), (0.585, 0.568)] { out.append(band(a, b, paint, opacity: 0.95)) }
      // vạch xuất phát chéo làn, và vạch so le của từng làn phía bên kia
      func mark(_ deg: Double, _ from: Double, _ to: Double, _ w: Double) -> Element {
        let half = w / 2, a = KoaPlatform.at(deg - half, from), b = KoaPlatform.at(deg - half, to), d = KoaPlatform.at(deg + half, to), e = KoaPlatform.at(deg + half, from)
        return KoaBedroom.path("M\(n(a.x)) \(n(a.y))L\(n(b.x)) \(n(b.y))L\(n(d.x)) \(n(d.y))L\(n(e.x)) \(n(e.y))Z", paint, opacity: 0.95)
      }
      out += [mark(126, 0.575, 0.935, 3), mark(38, 0.756, 0.935, 1.8), mark(28, 0.576, 0.756, 1.8)]
      out += [lit]
      out += bevel(y, rx, ry, c("#FFE3D0", "#E9A98A"), 0.55)
      return out
    }

    /// Vô địch: đá đen hai bậc, thành trên khía như trụ đài, viền đồng ở mép và một vành đồng khảm trên mặt.
    func champion() -> [Element] {
      let top = c("#38393E", "#222328"), riser = c("#2A2B30", "#17181C"), brass = c("#D0A455", "#DDB263"), dim = c("#8F6D34", "#8A6930")
      func veins(_ d: String) -> Element { KoaBedroom.line(d, "#FFFFFF", width: 0.8, opacity: 0.13) }
      var out: [Element] = [ground(434, 156, 35)]
      out += tier(426, 156, 35, 10, side: riser, top: top)
      out += [KoaBedroom.ellipse(x, 427.6, 144, 32.6, "#000000", opacity: 0.34), arc(426.4, 156, 35, dim, 1.4)]
      out += tier(y, rx, ry, 14, side: riser, top: top)
      out += [
        flutes(y + 3.2, rx, ry, 8.6, "#000000", every: 3, width: 2, opacity: 0.5), flutes(y + 3.2, rx, ry, 8.6, "#FFFFFF", every: 3, width: 0.5, opacity: 0.2),
        arc(y + 12.6, rx, ry, dim, 1.2), arc(y + 1.2, rx, ry, brass, 2.6), arc(y, rx, ry, c("#F6DFA6", "#FBE2A6"), 0.8),
        arc(y, rx, ry, brass, 1, front: false, opacity: 0.7),
        onTop([veins("M62 418C110 402 150 408 196 396S280 384 326 390"), veins("M196 396C214 408 250 420 268 440")]), band(0.86, 0.828, brass), band(0.8, 0.792, brass, opacity: 0.7),
        lit, sheen(light ? 0.1 : 0.06),
      ]
      return out
    }
  }
}
