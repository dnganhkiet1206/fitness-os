import Foundation

/// Koa's attic bedroom scene, shown during the user's sleep hours.
///
/// Phòng ngủ gác mái của Koa (Kiệt duyệt mock 30/10): cảnh riêng, khác hẳn sân khấu. Koa ở đây
/// trong giờ ngủ của người dùng (`KoaMood.SleepWindow`).
///
/// Cùng toạ độ với phòng chính (390 × `StudioScene.sceneBottom`). Tách lớp để app cho Koa thở:
/// `back` (phòng, giường, gối) · `live` (đồ động) · Koa · `duvet` · `cover` (kệ, giày) · `moonlight` · `shade`.
/// Không thêm hình của Koa: cả người là hình thật (`KoaRender.figure`), dáng ngồi xoay nằm
/// cuộn tròn trên gối (Kiệt chọn mock 31/10), chăn đắp tới cổ, nổi hình thân bên dưới.
public enum KoaBedroom {
  typealias Element = KoaRender.Element

  /// Koa trên giường: tâm đầu, cỡ, góc (độ); `(120, 110)` là tâm đầu trên hình 240 × 300.
  public static let sleeper = (x: 104.0, y: 340.0, scale: 0.5, angle: -74.0, anchorX: 120.0, anchorY: 110.0)
  /// Chân chăn: chăn phồng lên xẹp xuống quanh mép này khi Koa thở.
  public static let coverBottom = 424.0
  /// Sàn kéo dài dưới cảnh, nằm dưới thẻ nội dung phủ lên (bố cục tràn viền, Kiệt 31/10).
  public static let tail = 28.0
  public static var height: Double { StudioScene.sceneBottom + tail }

  struct Palette {
    var wallTop, wallBottom, panel, beam, roof, floorTop, floorBottom: String
    var skyTop, skyBottom, moon, hill, curtainEdge, curtainMid, stem, leafA, leafB, vase, bulb, picture: String
    var bookA, bookB, bookC, rug, rugStripe, wood, woodDark, mattress, pillow: String
    var duvetTop, duvetBottom, fold, dumbbell, shoe, moonlight: String
    var slat, slatGap, led, brass, throwA, throwB: String
    var star, bulbGlow, sconceGlow, vignette, moonlightAlpha: Double
  }

  /// Màu mảng tường lướt qua khi chuyển phòng, thân và hai viền. Phần cao hơn tranh dùng đúng màu
  /// này để liền với `wall`.
  public static func wallColor(light: Bool) -> (body: String, edge: String) {
    light ? ("#B58D66", "#8F6440") : ("#1B1420", "#2C2230")
  }
  public static let wallEdge = 7.0

  /// Phần gác mái khung dọc (02/11, theo mock đã duyệt): hai mái dốc của tranh gốc đi tiếp lên tới
  /// nóc nhà; sàn gỗ đi tiếp xuống đáy màn, có rương đồ.
  /// Cùng toạ độ với `back`: y âm là phần trên tranh, y lớn hơn `height` là phần dưới tranh.
  /// `reach`: màn rộng (`StudioTall.Wide`) thì hai mái đi tiếp xuống tận sàn, như một gác mái chữ A.
  public static func tall(light: Bool, reach: Double = 0) -> [KoaRender.Element] {
    let c = light ? day : night
    let apex = (x: 195.0, y: -129.0)
    let left = -60 - reach, right = 450 + reach, wide = 510 + 2 * reach, rim = brim(reach)
    // mái ở mép màn: đúng độ dốc của tranh gốc, dưới chân tường thì sàn đè lên
    let eave = apex.y + (apex.x - left) * 280 / 255
    var out: [Element] = [
      Element(
        "Defs",
        kids: [
          linear("tallBedFloor", [(0, c.floorBottom), (1, c.floorTop)]),
          Element(
            "LinearGradient", ["id": .string("tallBedEdge"), "x1": .number(0), "y1": .number(0), "x2": .number(1), "y2": .number(0)],
            kids: [
              Element("Stop", ["offset": .number(0), "stopColor": .string("#000000"), "stopOpacity": .number(c.vignette)]),
              Element("Stop", ["offset": .number(0.5), "stopColor": .string("#000000"), "stopOpacity": .number(0)]),
              Element("Stop", ["offset": .number(1), "stopColor": .string("#000000"), "stopOpacity": .number(c.vignette)]),
            ]),
        ]),
      // nóc nhà: tường gable ở giữa, hai mái dốc hai bên
      path("M\(left) -420H\(right)V360H\(left)Z", c.wallTop),
      path("M\(left) -420H\(right)V\(eave)L\(apex.x) \(apex.y)L\(left) \(eave)Z", c.roof),
      line("M\(left) \(eave)L\(apex.x) \(apex.y)L\(right) \(eave)", c.beam, width: 10),
    ]
    // rầm mái toả ra từ nóc, gần máy thì dày hơn
    for (x, w) in [(-30.0, 7.0), (60, 5.0), (140, 4.0), (250, 4.0), (330, 5.0), (420, 7.0)] {
      out.append(line("M\(apex.x) -260L\(x) -440", c.beam, width: w, opacity: 0.5))
    }
    // màn rộng: ván ốp mái chạy liền từ nóc xuống (phần dưới do `back` vẽ tiếp)
    if reach > 0 {
      for a in stride(from: 52.0, to: left, by: -26) {
        let y = -(apex.x - a) * 57 / 52
        out += [
          line("M\(a) 0L\(apex.x) \(y)", "#000000", width: 1.2, opacity: 0.18),
          line("M\(390 - a) 0L\(apex.x) \(y)", "#000000", width: 1.2, opacity: 0.18),
        ]
      }
    }
    out.append(line("M\(apex.x) -440V\(apex.y)", c.beam, width: 9))
    // đầu hồi ốp ván đứng, rồi vì kèo: trụ giữa, hai thanh chống, xà ngang gác lên hai mái (dây đèn treo từ xà này)
    for x in stride(from: 95.0, to: 300, by: 20) where x != 195 {
      out.append(line("M\(x) \(apex.y + abs(x - apex.x) * 280 / 255 + 6)V-12", "#000000", width: 1, opacity: 0.12))
    }
    out += [
      line("M195 -122V-10", c.beam, width: 8), line("M193 -52L142 -10M197 -52L248 -10", c.beam, width: 6),
      rect(82, -16, 226, 16, c.beam, r: 1.5), rect(84, -15, 222, 1.6, "#FFFFFF", opacity: 0.14),
      rect(82, -4, 226, 4, "#000000", opacity: 0.16), rect(188, -13, 14, 9, c.woodDark, r: 1.5),
    ]
    // sàn đi tiếp từ đúng màu cuối của sàn tranh, ván hội tụ cùng điểm với tranh
    out += [rect(left, 360, wide, height - 359, c.floorBottom), rect(left, height, wide, 444, "url(#tallBedFloor)")]
    let planks = (reach / 1.26 / 62).rounded(.up) * 62
    let first = -160 - (reach / 0.62 / 62).rounded(.up) * 62
    func top(_ x: Double) -> Double { 195 + (x - 195) * 1.26 }
    func low(_ x: Double) -> Double { 195 + (x - 195) * 1.9 }
    for x in stride(from: -408.0 - planks, to: 820 + planks, by: 62) {
      // cùng mạch và cùng sắc đậm nhạt với ván của `floor`
      let i = Int(((x - first) / 62).rounded()), tone = ((i % 3) + 3) % 3
      if tone != 0 {
        out.append(
          path("M\(top(x)) \(height)H\(top(x + 62))L\(low(x + 62)) 900H\(low(x))Z", tone == 1 ? "#FFFFFF" : "#000000", opacity: tone == 1 ? 0.035 : 0.06))
      }
      out.append(line("M\(top(x)) \(height)L\(low(x)) 900", "#000000", width: 1.2, opacity: 0.16))
    }
    // rương đồ ở góc phải, nằm trọn trong màn
    out += [
      ellipse(322, height + 52, 58, 6, "#000000", opacity: 0.28), rect(274, height + 14, 96, 38, c.wood, r: 4),
      rect(274, height + 17, 96, 5, "#000000", opacity: 0.16), rect(270, height + 2, 104, 16, c.wood, r: 5),
      rect(270, height + 2, 104, 1.6, "#FFFFFF", r: 0.8, opacity: 0.18), rect(288, height + 2, 7, 50, c.woodDark), rect(349, height + 2, 7, 50, c.woodDark),
      rect(315, height + 13, 14, 10, c.brass, r: 2), rect(320.6, height + 16, 2.8, 4.4, c.woodDark, r: 1.2),
      // tối dần ra hai mép đúng như `shade`, để phần mới liền với tranh
      rect(-rim, -420, 390 + 2 * rim, height + 864, "url(#tallBedEdge)"),
    ]
    return out
  }

  /// `reach` làm tròn xuống bậc 10 nên tranh thừa thêm một bậc cho kín mép màn; điện thoại vẫn là 0.
  static func brim(_ reach: Double) -> Double { reach > 0 ? reach + 12 : 0 }

  static let night = Palette(
    wallTop: "#33304A", wallBottom: "#29263A", panel: "#2C2433", beam: "#5A3E2E", roof: "#4A3227", floorTop: "#4C3326",
    floorBottom: "#33221B", skyTop: "#17224E", skyBottom: "#3B3A73", moon: "#F2E3B3", hill: "#141A38",
    curtainEdge: "#7A5A58", curtainMid: "#94716C", stem: "#7E9C86", leafA: "#7FA890", leafB: "#5F8A74", vase: "#C9B8A0",
    bulb: "#FFE2AD", picture: "#2B2533", bookA: "#7E5E8E", bookB: "#C08A52", bookC: "#5F8A74", rug: "#8A7466",
    rugStripe: "#5E463B", wood: "#6B4A35", woodDark: "#55392A", mattress: "#D9CDBB", pillow: "#EFE6D6",
    duvetTop: "#5C8A76", duvetBottom: "#3D6556", fold: "#E6DAC4", dumbbell: "#3A3F52", shoe: "#A4553A",
    moonlight: "#CFD6FF", slat: "#5B3F30", slatGap: "#2B1C18", led: "#FFC98A", brass: "#C79A56", throwA: "#A4553A",
    throwB: "#E3C9A4", star: 0.85, bulbGlow: 0.55, sconceGlow: 0.42, vignette: 0.5, moonlightAlpha: 0.2)

  static let day = Palette(
    wallTop: "#F3E6D2", wallBottom: "#EAD9C0", panel: "#E2CFB1", beam: "#B58D66", roof: "#D8B88F", floorTop: "#CFA679",
    floorBottom: "#B98D62", skyTop: "#8FB7DC", skyBottom: "#F7D9B0", moon: "#FFF3CF", hill: "#A7B89A",
    curtainEdge: "#E9DFD0", curtainMid: "#F8F1E5", stem: "#6F8C78", leafA: "#7FA890", leafB: "#5F8A74", vase: "#FFFFFF",
    bulb: "#FFD58A", picture: "#F9F3E8", bookA: "#9C7BB0", bookB: "#D29A5C", bookC: "#6F9C85", rug: "#E6D2B5",
    rugStripe: "#C7A27C", wood: "#A9794F", woodDark: "#8F6440", mattress: "#FBF5EA", pillow: "#FFFFFF",
    duvetTop: "#7FAE98", duvetBottom: "#5E8E79", fold: "#F5ECDD", dumbbell: "#4A5166", shoe: "#C46C4A",
    moonlight: "#FFF6DC", slat: "#C79C72", slatGap: "#9A7049", led: "#FFF1D2", brass: "#C99A4E", throwA: "#C46C4A",
    throwB: "#F6E6CB", star: 0, bulbGlow: 0.4, sconceGlow: 0.3, vignette: 0.16, moonlightAlpha: 0.45)

  // MARK: - Mảnh vẽ

  static func path(_ d: String, _ fill: String? = nil, opacity: Double? = nil) -> Element {
    var p: [String: KoaScene.Value] = ["d": .string(d), "fill": .string(fill ?? "none")]
    if let opacity { p["opacity"] = .number(opacity) }
    return Element("Path", p)
  }

  static func line(_ d: String, _ colour: String, width: Double, opacity: Double? = nil) -> Element {
    var p: [String: KoaScene.Value] = [
      "d": .string(d), "fill": .string("none"), "stroke": .string(colour), "strokeWidth": .number(width),
      "strokeLinecap": .string("round"),
    ]
    if let opacity { p["opacity"] = .number(opacity) }
    return Element("Path", p)
  }

  static func rect(_ x: Double, _ y: Double, _ w: Double, _ h: Double, _ fill: String, r: Double = 0, opacity: Double? = nil) -> Element {
    var p: [String: KoaScene.Value] = [
      "x": .number(x), "y": .number(y), "width": .number(w), "height": .number(h), "rx": .number(r), "fill": .string(fill),
    ]
    if let opacity { p["opacity"] = .number(opacity) }
    return Element("Rect", p)
  }

  static func ellipse(_ cx: Double, _ cy: Double, _ rx: Double, _ ry: Double, _ fill: String, opacity: Double? = nil) -> Element {
    var p: [String: KoaScene.Value] = ["cx": .number(cx), "cy": .number(cy), "rx": .number(rx), "ry": .number(ry), "fill": .string(fill)]
    if let opacity { p["opacity"] = .number(opacity) }
    return Element("Ellipse", p)
  }

  static func linear(_ id: String, _ stops: [(Double, String)], horizontal: Bool = false) -> Element {
    Element(
      "LinearGradient", ["id": .string(id), "x1": .number(0), "y1": .number(0), "x2": .number(horizontal ? 1 : 0), "y2": .number(horizontal ? 0 : 1)],
      kids: stops.map { Element("Stop", ["offset": .number($0.0), "stopColor": .string($0.1)]) })
  }

  static func glow(_ id: String, _ colour: String, _ alpha: Double, from: Double = 0) -> Element {
    Element(
      "RadialGradient", ["id": .string(id), "cx": .number(0.5), "cy": .number(0.5), "r": .number(0.5)],
      kids: [
        Element("Stop", ["offset": .number(from), "stopColor": .string(colour), "stopOpacity": .number(alpha)]),
        Element("Stop", ["offset": .number(1), "stopColor": .string(colour), "stopOpacity": .number(0)]),
      ])
  }

  /// Quay + dời (`rotate` rồi `translate` của SVG).
  static func place(_ x: Double, _ y: Double, degrees a: Double, _ kids: [Element]) -> Element {
    let r = a * .pi / 180
    return Element("G", matrix: [cos(r), sin(r), -sin(r), cos(r), x, y], kids: kids)
  }

  static func leaf(_ x: Double, _ y: Double, _ angle: Double, _ l: Double, _ colour: String) -> Element {
    place(
      x, y, degrees: angle,
      [path("M0 0C\(l * 0.35) \(-l * 0.2) \(l * 0.8) \(-l * 0.14) \(l) 0C\(l * 0.8) \(l * 0.14) \(l * 0.35) \(l * 0.2) 0 0Z", colour)])
  }

  // MARK: - Lớp

  /// Phòng, giường, gối, đèn: nằm dưới đầu Koa. `reach`: như `tall`.
  public static func back(light: Bool, reach: Double = 0) -> [KoaRender.Element] {
    let c = light ? day : night
    let reach = brim(reach), left = -reach, right = 390 + reach, wide = 390 + 2 * reach
    let defs = Element(
      "Defs",
      kids: [
        linear("bedWall", [(0, c.wallTop), (1, c.wallBottom)]), linear("bedFloor", [(0, c.floorTop), (1, c.floorBottom)]),
        linear("bedSlat", [(0, c.slat), (1, c.woodDark)]), glow("bedLed", c.led, light ? 0.5 : 0.36),
        linear("bedHead", [(0, c.duvetTop), (1, c.duvetBottom)]), linear("bedPillow", [(0, c.pillow), (1, c.fold)]),
      ])
    var out: [Element] = [defs, rect(left, 0, wide, height, "url(#bedWall)")]
    // bóng xà ngang hắt xuống tường
    out += [rect(70, 0, 250, 7, "#000000", opacity: 0.16), rect(70, 7, 250, 7, "#000000", opacity: 0.07)]
    out.append(rect(left, 300, wide, 66, c.panel))
    let boards = (reach / 64).rounded(.up) * 64
    for x in stride(from: 10.0 - boards, to: right, by: 64) {
      out += [rect(x, 311, 52, 42, "#000000", r: 2.5, opacity: 0.12), line("M\(x + 2) 352.4H\(x + 50)", "#FFFFFF", width: 0.9, opacity: light ? 0.5 : 0.08)]
    }
    out += [rect(left, 297, wide, 5, c.beam), rect(left, 297, wide, 1.2, "#FFFFFF", opacity: light ? 0.4 : 0.14)]
    out += headwall(c, left: left)
    // trần dốc; màn rộng thì mái đi tiếp tới mép màn, phần quá chân tường bị sàn đè lên
    let eave = 86 + reach * 86 / 78
    out += [path("M\(left) 0H78L\(left) \(eave)Z", c.roof), path("M\(right) 0H312L\(right) \(eave)Z", c.roof)]
    if reach == 0 {
      for (a, b, h) in [(26.0, 0.0, 29.0), (52, 0, 57), (364, 390, 29), (338, 390, 57)] {
        out.append(line("M\(a) 0L\(b) \(h)", "#000000", width: 1.2, opacity: 0.18))
      }
    } else {
      for a in stride(from: 52.0, to: left, by: -26) {
        let h = (a - left) * 57 / 52
        out += [
          line("M\(a) 0L\(left) \(h)", "#000000", width: 1.2, opacity: 0.18),
          line("M\(390 - a) 0L\(right) \(h)", "#000000", width: 1.2, opacity: 0.18),
        ]
      }
    }
    // bóng mái trên tường rồi tới rầm mái
    out += [line("M\(left) \(eave + 9)L84 0", "#000000", width: 8, opacity: 0.12), line("M\(right) \(eave + 9)L306 0", "#000000", width: 8, opacity: 0.12)]
    out += [line("M\(left) \(eave)L78 0", c.beam, width: 10), line("M\(right) \(eave)L312 0", c.beam, width: 10)]
    out += floor(c, left: left, right: right, wide: wide, reach: reach) + pictures(c) + rug(c) + bed(c)
    return out
  }

  /// Vách nan gỗ sau đầu giường, dải đèn ấm trên nóc vách: cùng chất liệu với phòng tập.
  static func headwall(_ c: Palette, left: Double) -> [Element] {
    let top = 236.0, end = 188.0
    var out: [Element] = [ellipse(94, top - 2, 128, 34, "url(#bedLed)"), rect(left, top, end - left, 128, c.slatGap)]
    for x in stride(from: end - 9, to: left - 9, by: -11) {
      let from = max(x, left), w = x + 8.4 - from
      if w > 0 { out += [rect(from, top, w, 128, "url(#bedSlat)"), rect(from, top, min(w, 1.2), 128, "#FFFFFF", opacity: 0.12)] }
    }
    out += [
      rect(left, top, end - left, 9, "#FFFFFF", opacity: 0.08), rect(left, top - 4, end - left + 2, 5, c.wood),
      rect(left, top - 5.4, end - left + 2, 1.6, c.led, opacity: 0.95), rect(end, top, 5, 128, "#000000", opacity: 0.16),
    ]
    return out
  }

  /// Sàn gỗ hội tụ, ván đậm nhạt xen nhau và có mạch nối.
  static func floor(_ c: Palette, left: Double, right: Double, wide: Double, reach: Double) -> [Element] {
    var out: [Element] = [rect(left, 364, wide, height - 364, "url(#bedFloor)")]
    let planks = (reach / 0.62 / 62).rounded(.up) * 62
    func at(_ x: Double, _ v: Double) -> Double { 195 + (x - 195) * (0.62 + 0.64 * v) }
    for (i, x) in stride(from: -160.0 - planks, to: 560 + planks, by: 62).enumerated() {
      if i % 3 != 0 {
        out.append(
          path("M\(at(x, 0)) 366H\(at(x + 62, 0))L\(at(x + 62, 1)) \(height)H\(at(x, 1))Z", i % 3 == 1 ? "#FFFFFF" : "#000000", opacity: i % 3 == 1 ? 0.035 : 0.06))
      }
      out.append(line("M\(at(x, 0)) 366L\(at(x, 1)) \(height)", "#000000", width: 1, opacity: 0.18))
      let v = [0.2, 0.62, 0.36, 0.84][i % 4], y = 366 + (height - 366) * v
      out.append(line("M\(at(x, v)) \(y)H\(at(x + 62, v))", "#000000", width: 0.9, opacity: 0.16))
    }
    // chân tường, và bóng của nó trên sàn
    out += [rect(left, 360, wide, 7, c.beam), rect(left, 360, wide, 1.3, "#FFFFFF", opacity: 0.12), rect(left, 367, wide, 9, "#000000", opacity: 0.14)]
    return out
  }

  /// Những thứ động của phòng ở giây `t`: sao, mây, sao băng (hoặc chim ban ngày), rèm, lá,
  /// dây đèn, đèn tường, bướm đêm, bụi trong ánh trăng. Vẽ lại mỗi nhịp, nên giữ ít mảnh.
  public static func live(t: Double, light: Bool, zzz: Bool, lamp: Bool = true, moon: Double = 0.18) -> [KoaRender.Element] {
    let c = light ? day : night
    let defs = Element(
      "Defs",
      kids: [
        linear("bedSky", [(0, c.skyTop), (1, c.skyBottom)]),
        linear(
          "bedCurtain", [(0, c.curtainEdge), (0.18, c.curtainMid), (0.36, c.curtainEdge), (0.58, c.curtainMid), (0.76, c.curtainEdge), (1, c.curtainMid)],
          horizontal: true),
        glow("bedHalo", c.moon, light ? 0.75 : 0.34),
        glow("bedBulb", "#FFC978", c.bulbGlow), glow("bedSconce", "#FFB95E", c.sconceGlow),
        Element("ClipPath", ["id": .string("bedArch")], kids: [path("M204 212V120A62 62 0 0 1 328 120V212Z", "#000000")]),
      ])
    // cả cụm cửa sổ lùi vào một chút để rèm không chạm rầm mái
    let frame = Element("G", matrix: [1, 0, 0, 1, -9, 0], kids: window(c, t, moon: moon) + vase(c, t))
    return [defs, frame] + lights(c, t, on: lamp) + sconce(c, t, on: lamp) + (lamp ? wings(light, t) : []) + motes(c, t)
      + (zzz ? snore(c, t) : [])
  }

  static func window(_ c: Palette, _ t: Double, moon: Double) -> [Element] {
    let dark = c.star > 0
    var sky: [Element] = [rect(196, 36, 140, 184, "url(#bedSky)")]
    for (i, s) in [(226.0, 92.0, 1.0), (306, 74, 1.2), (240, 134, 0.9), (300, 128, 0.8), (218, 116, 0.8), (316, 152, 0.9), (258, 64, 0.8), (282, 150, 0.7)].enumerated()
    where dark {
      let twinkle = 0.6 + 0.4 * sin(t * (1.1 + Double(i) * 0.31) + Double(i) * 1.7)
      sky.append(ellipse(s.0, s.1, s.2, s.2, "#FFFFFF", opacity: c.star * twinkle))
    }
    // đêm: trăng đúng pha của hôm ấy, phần khuất vẫn thấy mờ. Ngày: mặt trời thấp.
    sky.append(ellipse(290, 110, 46, 46, "url(#bedHalo)"))
    if dark {
      sky += [ellipse(290, 110, 17, 17, c.moon, opacity: 0.12), path(StudioScene.moonPath(cx: 290, cy: 110, r: 17, phase: moon), c.moon)]
    } else {
      sky.append(ellipse(290, 110, 15, 15, c.moon))
    }
    // mây trôi ngang qua khung cửa
    for (speed, y, r) in [(5.0, 122.0, 1.0), (3.2, 162.0, 0.72)] {
      let x = 172 + (t * speed).truncatingRemainder(dividingBy: 200)
      sky.append(
        path(
          "M\(x) \(y)q\(9 * r) \(-13 * r) \(22 * r) \(-6 * r)q\(13 * r) \(-9 * r) \(24 * r) \(2 * r)q\(13 * r) \(-1 * r) \(13 * r) \(6 * r)H\(x)Z",
          dark ? "#8C8FC4" : "#FFFFFF", opacity: dark ? 0.26 : 0.8))
    }
    sky.append(contentsOf: flyby(c, t))
    // hai lớp đồi và hàng thông
    sky.append(path("M196 196Q222 170 250 186Q284 162 336 188V222H196Z", c.hill, opacity: 0.55))
    sky.append(path("M196 210Q226 188 258 200Q290 184 336 204V222H196Z", c.hill))
    for (x, h) in [(212.0, 20.0), (221, 14), (302, 22), (312, 16), (321, 24)] {
      let y = 206.0
      sky.append(path("M\(x - h * 0.3) \(y)L\(x) \(y - h)L\(x + h * 0.3) \(y)ZM\(x - h * 0.24) \(y - h * 0.34)L\(x) \(y - h * 1.12)L\(x + h * 0.24) \(y - h * 0.34)Z", c.hill))
    }
    let sway = 3 * sin(t * 0.47), lag = 3 * sin(t * 0.47 - 0.8)
    let rod = 50.0
    return [
      path("M192 220V120A74 74 0 0 1 340 120V220Z", "#000000", opacity: 0.14),
      path("M196 218V120A70 70 0 0 1 336 120V218Z", c.beam),
      Element("G", ["clipPath": .string("url(#bedArch)")], kids: sky),
      // song cửa, rồi vệt kính rất nhạt
      line("M266 60V212M204 144H328", c.beam, width: 3.6), line("M200.5 214V120A65.5 65.5 0 0 1 331.5 120V214", "#FFFFFF", width: 1, opacity: dark ? 0.12 : 0.4),
      path("M212 206L242 76H252L222 206Z", "#FFFFFF", opacity: 0.05),
      // bệ cửa
      rect(186, 219, 160, 5, "#000000", r: 2, opacity: 0.2), rect(184, 211, 164, 10, c.wood, r: 2.5), rect(186, 211.6, 160, 1.6, "#FFFFFF", r: 0.8, opacity: 0.2),
      // thanh treo và rèm vải lanh dài, buộc hai bên
      rect(176, rod - 1.8, 180, 3.6, c.brass, r: 1.8), ellipse(176, rod, 3.4, 3.4, c.brass), ellipse(356, rod, 3.4, 3.4, c.brass),
      path(
        "M181 \(rod)H222C224 96 220 150 197 184C\(203 + sway / 2) 222 \(198 + sway) 262 \(192 + sway) 290C\(186 + sway) 293 \(178 + sway) 293 \(172 + sway) 290C\(168 + sway / 2) 204 176 112 181 \(rod)Z",
        "url(#bedCurtain)"),
      path(
        "M351 \(rod)H310C308 96 312 150 335 184C\(329 + lag / 2) 222 \(334 + lag) 262 \(340 + lag) 290C\(346 + lag) 293 \(354 + lag) 293 \(360 + lag) 290C\(364 + lag / 2) 204 356 112 351 \(rod)Z",
        "url(#bedCurtain)"),
      line("M193 \(rod + 6)C194 90 190 140 184 180M208 \(rod + 6)C209 92 204 140 190 180", "#000000", width: 1.2, opacity: 0.1),
      line("M339 \(rod + 6)C338 90 342 140 348 180M324 \(rod + 6)C323 92 328 140 342 180", "#000000", width: 1.2, opacity: 0.1),
      line("M174 182Q187 190 199 183", c.brass, width: 3.4), line("M333 183Q345 190 358 182", c.brass, width: 3.4),
    ]
  }

  /// Đêm: sao băng mỗi ~23 giây. Ngày: chim bay ngang.
  static func flyby(_ c: Palette, _ t: Double) -> [Element] {
    if c.star > 0 {
      let u = t.truncatingRemainder(dividingBy: 23) / 0.9
      guard u < 1 else { return [] }
      let x = 318 - 70 * u, y = 66 + 34 * u
      return [line("M\(x) \(y)L\(x + 22) \(y - 11)", "#FFFFFF", width: 1.2, opacity: sin(u * .pi) * 0.9)]
    }
    let u = t.truncatingRemainder(dividingBy: 17) / 8
    guard u < 1 else { return [] }
    let x = 196 + 150 * u, y = 110 - 14 * sin(u * 3), flap = 3 * sin(t * 13)
    return [line("M\(x - 6) \(y - flap)Q\(x - 2) \(y - 2) \(x) \(y)Q\(x + 2) \(y - 2) \(x + 6) \(y - flap)", "#5A6878", width: 1.3)]
  }

  /// Cành bạch đàn trên bệ cửa sổ, lá lay theo gió nhẹ.
  static func vase(_ c: Palette, _ t: Double) -> [Element] {
    var out = [line("M233 200L231 158M233 186L219 164M233 182L248 160", c.stem, width: 1.3)]
    for (i, v) in [(-120.0, 18.0), (-70, 20), (-150, 16), (-40, 18), (-100, 21), (-20, 14), (-165, 13)].enumerated() {
      let lay = 4 * sin(t * 0.8 + Double(i) * 1.3)
      out.append(leaf(229 + Double(i) * 1.4, 182 - Double(i) * 5, v.0 + lay, v.1, i % 2 == 1 ? c.leafA : c.leafB))
    }
    out += [
      path("M223 191H243L240 211H226Z", c.vase), path("M236 191H243L240 211H234Z", "#000000", opacity: 0.1), rect(221.6, 188, 22.8, 5, c.vase, r: 1.6),
    ]
    return out
  }

  /// Dây đèn lắc rất khẽ, mỗi bóng nhấp nháy một nhịp riêng; tắt đèn thì chỉ còn bóng tối trên dây.
  static func lights(_ c: Palette, _ t: Double, on lit: Bool) -> [Element] {
    let drift = 1.2 * sin(t * 0.6)
    // treo từ xà ngang, trên thanh rèm: không vắt qua cửa sổ
    var out = [line("M88 0Q\(130 + drift) 34 172 2Q\(196 + drift) 22 222 2Q\(262 + drift) 30 302 0", c.beam, width: 1.1)]
    for (i, p) in [(104.0, 10.5), (130, 17.5), (155, 12.0), (196, 12.0), (238, 10.5), (262, 15.5), (286, 9.5)].enumerated() {
      let x = p.0 + drift * 0.6, y = p.1 + 2
      let on = 0.68 + 0.32 * sin(t * (1.3 + Double(i) * 0.23) + Double(i) * 2.1)
      guard lit else {
        out.append(ellipse(x, y + 2, 2.4, 2.9, c.beam))
        continue
      }
      out += [ellipse(x, y + 1, 12, 12, "url(#bedBulb)", opacity: on), ellipse(x, y + 2, 2.4, 2.9, c.bulb, opacity: 0.6 + 0.4 * on)]
    }
    return out
  }

  /// Tâm đèn ngủ đầu giường, để app đặt vùng chạm.
  public static let lamp = (x: 53.0, y: 263.0)
  /// Phòng tối đi bao nhiêu khi tắt đèn.
  public static func lampOffDim(light: Bool) -> Double { light ? 0.16 : 0.34 }

  /// Đèn tường cháy thở nhẹ; tắt thì chỉ còn chao đèn.
  static func sconce(_ c: Palette, _ t: Double, on: Bool) -> [Element] {
    // chao vải hình thang có viền đồng, thân đèn vẽ cùng giường
    let shade = Element(
      "G",
      kids: [
        path("M37 274L45 251H61L69 274Z", on ? "#FFD591" : "#8C7A66"), line("M37.6 273.4H68.4M45.4 251.6H60.6", c.brass, width: 1.6),
        line("M50 253L46 272M56 253L60 272", "#000000", width: 0.8, opacity: 0.08),
      ])
    guard on else { return [shade] }
    let r = 62 + 2.5 * sin(t * 1.9) + 1.2 * sin(t * 5.3)
    return [ellipse(53, 264, r, r, "url(#bedSconce)"), shade]
  }

  /// Bướm đêm lượn quanh đèn tường (ban ngày là bướm tím).
  static func wings(_ light: Bool, _ t: Double) -> [Element] {
    let x = 52 + 26 * cos(t * 1.3) + 8 * cos(t * 3.1), y = 248 + 18 * sin(t * 1.7), w = 1.2 + 1.8 * abs(sin(t * 15))
    let colour = light ? "#9C7BB0" : "#E6DAC4"
    return [ellipse(x - w, y, w, 2.6, colour, opacity: 0.9), ellipse(x + w, y, w, 2.6, colour, opacity: 0.9)]
  }

  /// Bụi lơ lửng trong ánh sáng từ cửa sổ.
  static func motes(_ c: Palette, _ t: Double) -> [Element] {
    (0..<6).map { i in
      let n = Double(i)
      let u = (t * 0.05 + n * 0.17).truncatingRemainder(dividingBy: 1)
      return ellipse(216 + n * 17 + 7 * sin(t * 0.3 + n), 330 - 90 * u, 0.9, 0.9, c.moonlight, opacity: sin(u * .pi) * 0.7)
    }
  }

  /// Chữ z bay lên từ đầu Koa khi ngủ.
  static func snore(_ c: Palette, _ t: Double) -> [Element] {
    (0..<3).map { i in
      let u = (t / 4.5 + Double(i) / 3).truncatingRemainder(dividingBy: 1)
      let x = 138 + 34 * u + 4 * sin(u * 7), y = 300 - 62 * u, s = 4 + 5 * u
      return line("M\(x) \(y)H\(x + s)L\(x) \(y + s)H\(x + s)", c.star > 0 ? "#FFFFFF" : c.woodDark, width: 1.5, opacity: sin(u * .pi) * 0.75)
    }
  }

  static func pictures(_ c: Palette) -> [Element] {
    // một tranh núi, một khung logo; cùng mép dưới
    [
      rect(31, 131, 74, 88, "#000000", r: 2, opacity: 0.16), rect(28, 127, 74, 88, c.wood, r: 2), rect(32, 131, 66, 80, c.fold), rect(37, 136, 56, 70, c.skyBottom),
      ellipse(77, 154, 6, 6, c.moon), path("M37 188L55 164L66 178L74 168L93 192V206H37Z", c.hill, opacity: 0.75), path("M37 200L52 184L68 198L80 188L93 200V206H37Z", c.duvetBottom),
      rect(112, 164, 46, 55, "#000000", r: 2, opacity: 0.16), rect(109, 160, 46, 55, c.wood, r: 2), rect(112.5, 163.5, 39, 48, c.picture),
      path("M132 174L144 201H138.4L132 185.4L125.6 201H120Z", c.throwA),
    ]
  }

  static func rug(_ c: Palette) -> [Element] {
    // thảm len tròn dưới giường, hai vòng viền
    [
      ellipse(196, 449, 186, 34, "#000000", opacity: 0.2), ellipse(196, 446, 184, 33, c.rug), ellipse(196, 446, 172, 29.6, c.rugStripe, opacity: 0.55),
      ellipse(196, 446, 166, 28, c.rug), ellipse(196, 446, 150, 24, c.rugStripe, opacity: 0.3), ellipse(196, 446, 147, 23.2, c.rug),
    ]
  }

  static func bed(_ c: Palette) -> [Element] {
    [
      ellipse(172, 434, 156, 9, "#000000", opacity: 0.36),
      // thân giường gỗ có ngăn kéo, chân thấp
      rect(34, 420, 12, 14, c.woodDark, r: 2), rect(292, 420, 12, 14, c.woodDark, r: 2), rect(26, 388, 286, 36, c.wood, r: 5),
      rect(26, 388, 286, 2, "#FFFFFF", r: 1, opacity: 0.16), rect(26, 416, 286, 8, "#000000", r: 4, opacity: 0.16),
      rect(56, 395, 58, 22, c.woodDark, r: 3), rect(57.5, 396.5, 55, 19, c.wood, r: 2), rect(78, 404.6, 14, 2.6, c.brass, r: 1.3),
      // đầu giường bọc nệm, chân giường thấp
      path("M20 318C20 300 28 290 41 290C54 290 62 300 62 318V424H20Z", c.woodDark),
      path("M25 319C25 304 31 296 41 296C51 296 57 304 57 319V398H25Z", "url(#bedHead)"),
      line("M41 298V396", "#000000", width: 1.4, opacity: 0.16), line("M27 326H55M27 360H55", "#000000", width: 1.4, opacity: 0.12),
      ellipse(41, 326, 1.8, 1.8, c.brass), ellipse(41, 360, 1.8, 1.8, c.brass), line("M29 312C31 304 35 300 41 299.6", "#FFFFFF", width: 1.6, opacity: 0.24),
      path("M290 360C290 348 296 342 305 342C314 342 320 348 320 360V424H290Z", c.woodDark),
      path("M294 361C294 352 298 347 305 347C312 347 316 352 316 361V398H294Z", "url(#bedHead)"),
      // nệm dày
      rect(48, 362, 252, 30, c.mattress, r: 11), line("M58 378H292", "#000000", width: 1, opacity: 0.08),
      // hai gối, có viền chỉ
      path("M52 346C48 334 58 326 76 328H104C122 326 132 332 129 346C131 360 122 366 104 364H76C58 366 49 360 52 346Z", c.fold),
      path("M50 356C46 342 58 335 80 337H112C134 335 144 342 141 356C143 369 132 375 112 373H80C58 375 47 369 50 356Z", "url(#bedPillow)"),
      line("M56 357C54 347 63 341 80 342H112C128 341 137 346 136 356", "#000000", width: 1, opacity: 0.07),
      // cần đèn tường
      rect(49, 280, 8, 14, c.brass, r: 2.5), line("M53 282V274", c.brass, width: 2.4),
    ]
  }

  /// Chăn: nằm trên Koa, tách lớp để kéo lên lúc Koa vừa nằm xuống.
  public static func duvet(light: Bool) -> [KoaRender.Element] {
    let c = light ? day : night
    let top = "M130 384C136 352 146 322 172 316C198 310 216 334 244 344C274 352 298 358 306 376"
    let hem = "C309 390 307 404 305 413C304 420 298 425 288 424C272 421 262 428 246 425C230 421 220 428 204 425C188 421 176 428 160 425C148 422 140 425 128 424C120 424 116 418 116 408V400C116 392 126 392 130 384Z"
    var out: [Element] = [
      Element(
        "Defs",
        kids: [
          linear("bedDuvet", [(0, c.duvetTop), (1, c.duvetBottom)]), linear("bedThrow", [(0, c.throwA), (1, c.throwA)]),
          Element("ClipPath", ["id": .string("bedCover")], kids: [path(top + hem, "#000000")]),
        ]),
      path(top + hem, "url(#bedDuvet)"),
    ]
    // đường chần theo dáng người nằm dưới chăn; mỗi ô phồng sáng ở mép trên
    var quilt: [Element] = []
    for (y, k) in [(0.0, 0.16), (26, 0.14), (50, 0.12), (72, 0.1)] {
      quilt.append(line("M124 \(406 + y * 0.3)C140 \(368 + y * 0.72) 152 \(342 + y) 174 \(337 + y)C200 \(333 + y) 220 \(354 + y * 0.8) 246 \(363 + y * 0.72)C276 \(371 + y * 0.6) 296 \(376 + y * 0.6) 310 \(388 + y * 0.5)", "#000000", width: 1.5, opacity: k))
      quilt.append(line("M126 \(409 + y * 0.3)C142 \(371 + y * 0.72) 153 \(345 + y) 175 \(340 + y)C200 \(336 + y) 220 \(357 + y * 0.8) 246 \(366 + y * 0.72)C276 \(374 + y * 0.6) 296 \(379 + y * 0.6) 310 \(391 + y * 0.5)", "#FFFFFF", width: 1.6, opacity: 0.09))
    }
    for (a, b) in [(160.0, 152.0), (186, 184), (212, 215), (238, 244)] {
      quilt.append(line("M\(a) 312Q\(a + (b - a) * 0.4 + 5) 372 \(b) 428", "#000000", width: 1.5, opacity: 0.12))
    }
    quilt.append(path("M112 404H312V430H112Z", "#000000", opacity: 0.1))
    // khăn đan phủ chân giường
    quilt += [
      path("M254 340C258 368 257 398 251 430H312V340Z", "#000000", opacity: 0.12), path("M259 340C263 368 262 398 256 430H314V340Z", "url(#bedThrow)"),
      line("M268 344C272 370 271 398 265 430M297 350C302 374 301 400 296 430", c.throwB, width: 3, opacity: 0.85),
      line("M276 346C280 372 279 400 273 430M290 348C295 374 294 400 288 430", c.throwB, width: 1, opacity: 0.6),
    ]
    out += [Element("G", ["clipPath": .string("url(#bedCover)")], kids: quilt), line(top, "#FFFFFF", width: 1.8, opacity: 0.2)]
    for x in stride(from: 260.0, to: 300, by: 5) { out.append(line("M\(x) 424.5L\(x - 0.6) 430.5", c.throwB, width: 1.3, opacity: 0.8)) }
    // mép chăn lật ra, viền chỉ màu khăn
    out += [
      path("M116 402C118 392 126 392 130 384C136 377 149 379 149 390C149 402 143 412 141 424H128C120 424 116 418 116 410Z", c.fold),
      line("M144 389C145 400 139 411 137 423", c.throwA, width: 1.6, opacity: 0.8), line("M149 391C149 402 143 412 141 424", "#000000", width: 1.4, opacity: 0.12),
    ]
    return out
  }

  /// Kệ sách, đồ tập, dép, huy chương treo ở đầu giường.
  public static func cover(light: Bool) -> [KoaRender.Element] {
    let c = light ? day : night
    var out: [Element] = [
      // kệ thấp hai tầng
      ellipse(354, 425, 38, 5, "#000000", opacity: 0.34), rect(326, 418, 5, 8, c.woodDark), rect(376, 418, 5, 8, c.woodDark), rect(322, 326, 63, 94, c.wood, r: 3),
      rect(327, 332, 53, 38, c.slatGap, r: 1.5), rect(327, 375, 53, 40, c.slatGap, r: 1.5), rect(319, 322, 69, 6, c.wood, r: 2), rect(319, 322, 69, 1.5, "#FFFFFF", r: 0.7, opacity: 0.22),
      rect(327, 332, 53, 5, "#000000", opacity: 0.2), rect(327, 375, 53, 5, "#000000", opacity: 0.2),
    ]
    // sách, quyển cuối ngả vào chồng
    for (x, h, w, f) in [(330.0, 31.0, 7.0, c.duvetTop), (338, 27, 6, c.throwB), (345, 33, 8, c.throwA), (354, 28, 6, c.bookB)] {
      out += [rect(x, 370 - h, w, h, f, r: 1), rect(x + 1.4, 370 - h + 5, w - 2.8, 1.4, "#000000", opacity: 0.18)]
    }
    out.append(place(363, 370, degrees: 14, [rect(0, -29, 6.5, 29, c.leafB, r: 1)]))
    // thảm tập cuộn và tạ ấm ở tầng dưới
    out += [
      rect(329, 401, 26, 13, c.throwA, r: 6.5), ellipse(335.5, 407.5, 6, 6.2, c.throwA), ellipse(335.5, 407.5, 3.8, 4, "#000000", opacity: 0.18), ellipse(335.5, 407.5, 1.8, 1.9, c.throwB),
      line("M363.5 401C360 390 376 390 372.5 401", c.dumbbell, width: 3.4), path("M359 407C359 400 363 398 368 398C373 398 377 400 377 407C377 411 375 414.4 373 414.4H363C361 414.4 359 411 359 407Z", c.dumbbell),
      ellipse(364.5, 404, 2.4, 1.8, "#FFFFFF", opacity: 0.18),
    ]
    // trên nóc kệ: đồng hồ báo thức và bình nước
    out += [
      line("M333 321L331 323M345 321L347 323", c.brass, width: 2), ellipse(339, 312, 9.6, 9.6, c.brass), ellipse(339, 312, 7.4, 7.4, c.picture == "#2B2533" ? "#EFE6D6" : "#FFFFFF"),
      line("M339 312V306.8M339 312L342.6 313.6", "#3A2F2A", width: 1.3), ellipse(333, 303, 3, 2.4, c.brass), ellipse(345, 303, 3, 2.4, c.brass),
      rect(363, 299, 12, 23, c.duvetTop, r: 3), rect(365.4, 293.4, 7.2, 6, c.dumbbell, r: 1.6), rect(364.6, 301.5, 2, 17, "#FFFFFF", r: 1, opacity: 0.25), rect(363, 308, 12, 5, c.fold, opacity: 0.85),
      // huy chương treo ở đầu giường
      path("M31 288H37L43 312H38Z", c.throwA), path("M51 288H45L39 312H44Z", c.throwA), path("M36.4 288H37L43 312H42Z", "#000000", opacity: 0.15),
      ellipse(41, 317, 7, 7, c.brass), ellipse(41, 317, 5, 5, "#F2D28C"), path("M41 313L44 320.4H42.4L41 316.6L39.6 320.4H38Z", c.woodDark),
    ]
    // đôi dép cạnh giường
    for (x, y) in [(318.0, 452.0), (343, 456)] {
      out += [
        ellipse(x + 13, y + 5.4, 15, 2.6, "#000000", opacity: 0.28), path("M\(x) \(y + 2)C\(x) \(y - 2) \(x + 26) \(y - 2) \(x + 27) \(y + 2)C\(x + 27) \(y + 5) \(x) \(y + 5) \(x) \(y + 2)Z", c.fold),
        path("M\(x + 10) \(y + 2.6)C\(x + 10) \(y - 7) \(x + 24) \(y - 8) \(x + 27) \(y + 1.4)C\(x + 27) \(y + 4) \(x + 14) \(y + 4.6) \(x + 10) \(y + 2.6)Z", c.shoe),
        line("M\(x + 10.4) \(y + 1.4)C\(x + 11) \(y - 4) \(x + 14) \(y - 5) \(x + 16) \(y - 5.2)", c.throwB, width: 1.6),
      ]
    }
    return out
  }

  /// Ánh trăng in ô kính trên chăn: app làm nhoè cả lớp cho mềm.
  public static func moonlight(light: Bool) -> [KoaRender.Element] {
    let c = light ? day : night
    return [
      path("M214 368H258L232 420H186Z", c.moonlight, opacity: c.moonlightAlpha),
      path("M264 368H308L282 420H238Z", c.moonlight, opacity: c.moonlightAlpha),
    ]
  }

  /// Viền tối của cả cảnh, nằm trên cùng. `reach`: như `tall`.
  public static func shade(light: Bool, reach: Double = 0) -> [KoaRender.Element] {
    let c = light ? day : night
    // chỉ tối hai bên: tối trên dưới thì thành vệt ngang chỗ giáp phần gác mái và phần sàn của `tall`
    let vig = Element(
      "LinearGradient", ["id": .string("bedVig"), "x1": .number(0), "y1": .number(0), "x2": .number(1), "y2": .number(0)],
      kids: [
        Element("Stop", ["offset": .number(0), "stopColor": .string("#000000"), "stopOpacity": .number(c.vignette)]),
        Element("Stop", ["offset": .number(0.5), "stopColor": .string("#000000"), "stopOpacity": .number(0)]),
        Element("Stop", ["offset": .number(1), "stopColor": .string("#000000"), "stopOpacity": .number(c.vignette)]),
      ])
    let rim = brim(reach)
    return [Element("Defs", kids: [vig]), rect(-rim, 0, 390 + 2 * rim, height, "url(#bedVig)")]
  }

  /// Mảng tường giữa hai phòng, lướt qua phía trước lúc đổi phòng (dựng theo `height`).
  public static func wall(light: Bool) -> [KoaRender.Element] {
    let (body, edge) = wallColor(light: light)
    let w = KoaBedtime.wall
    return [rect(0, 0, w, height, body), rect(0, 0, wallEdge, height, edge), rect(w - wallEdge, 0, wallEdge, height, edge)]
  }
}
