import Foundation

/// Koa's attic bedroom scene, shown during the user's sleep hours.
///
/// Phòng ngủ gác mái của Koa (Kiệt duyệt mock 30/10; vách kính nhìn ra núi 24/12): cảnh riêng, khác hẳn sân khấu. Koa ở đây
/// trong giờ ngủ của người dùng (`KoaMood.SleepWindow`).
///
/// Cùng toạ độ với phòng chính (390 × `StudioScene.sceneBottom`). Tách lớp để app cho Koa thở:
/// `sky` (trăng, cực quang) · `back` (núi, phòng, giường, gối) · `live` (khung kính, rèm, đèn) · Koa · `duvet` · `cover` (kệ, giày) · `moonlight` · `shade`.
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
  /// nóc nhà; sàn gỗ đi tiếp xuống đáy màn.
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
        kids: floorGradients(c, light: light) + [
          KoaVista.skyGradient(light: light),
          Element(
            "LinearGradient", ["id": .string("tallBedEdge"), "x1": .number(0), "y1": .number(0), "x2": .number(1), "y2": .number(0)],
            kids: [
              Element("Stop", ["offset": .number(0), "stopColor": .string("#000000"), "stopOpacity": .number(c.vignette)]),
              Element("Stop", ["offset": .number(0.5), "stopColor": .string("#000000"), "stopOpacity": .number(0)]),
              Element("Stop", ["offset": .number(1), "stopColor": .string("#000000"), "stopOpacity": .number(c.vignette)]),
            ]),
        ]),
      // nóc nhà: tường gable ở giữa, hai mái dốc hai bên
      rect(left, -420, wide, 780, c.wallTop), rect(left, KoaVista.top, wide, KoaVista.sill - KoaVista.top, "url(#vistaSky)"),
      path("M\(left) -420H\(right)V\(eave)L\(apex.x) \(apex.y)L\(left) \(eave)Z", c.roof),
      line("M\(left) \(eave)L\(apex.x) \(apex.y)L\(right) \(eave)", c.beam, width: 10),
    ]
    out.insert(contentsOf: KoaVista.stars(light: light, left: left, right: right), at: 3)
    // rầm mái toả ra từ nóc, gần máy thì dày hơn
    for (x, w) in [(-30.0, 7.0), (60, 5.0), (140, 4.0), (250, 4.0), (330, 5.0), (420, 7.0)] {
      out.append(line("M\(apex.x) -260L\(x) -440", c.beam, width: w, opacity: 0.5))
    }
    // ván ốp mái chạy liền từ nóc xuống (phần dưới do `back` vẽ tiếp)
    for a in stride(from: 52.0, to: left, by: -26) {
      let y = -(apex.x - a) * 57 / 52
      out += [
        line("M\(a) 0L\(apex.x) \(y)", "#000000", width: 1.2, opacity: 0.18),
        line("M\(390 - a) 0L\(apex.x) \(y)", "#000000", width: 1.2, opacity: 0.18),
      ]
    }
    out.append(line("M\(apex.x) -440V\(apex.y)", c.beam, width: 9))
    // cùng một sàn với tranh (`floor`), nên chỗ hai lớp tan vào nhau không lộ
    out += floor(c, left: left, right: right, wide: wide) + floorLight()
    out += [
      // tối dần ra hai mép đúng như `shade`, để phần mới liền với tranh
      rect(-rim, -420, 390 + 2 * rim, height + 864, "url(#tallBedEdge)"),
    ]
    return out
  }

  /// `reach` làm tròn xuống bậc 10 nên tranh thừa thêm một bậc cho kín mép màn; điện thoại vẫn là 0.
  static func brim(_ reach: Double) -> Double { reach > 0 ? reach + 12 : 0 }

  static let night = Palette(
    wallTop: "#33304A", wallBottom: "#29263A", panel: "#2C2433", beam: "#5A3E2E", roof: "#4A3227", floorTop: "#574036",
    floorBottom: "#372823", skyTop: "#17224E", skyBottom: "#3B3A73", moon: "#F2E3B3", hill: "#141A38",
    curtainEdge: "#7A5A58", curtainMid: "#94716C", stem: "#7E9C86", leafA: "#7FA890", leafB: "#5F8A74", vase: "#C9B8A0",
    bulb: "#FFE2AD", picture: "#2B2533", bookA: "#7E5E8E", bookB: "#C08A52", bookC: "#5F8A74", rug: "#8A7466",
    rugStripe: "#5E463B", wood: "#6B4A35", woodDark: "#55392A", mattress: "#D9CDBB", pillow: "#EFE6D6",
    duvetTop: "#526590", duvetBottom: "#303E66", fold: "#E6DAC4", dumbbell: "#3A3F52", shoe: "#A4553A",
    moonlight: "#CFD6FF", slat: "#5B3F30", slatGap: "#2B1C18", led: "#FFC98A", brass: "#C79A56", throwA: "#A4553A",
    throwB: "#E3C9A4", star: 0.85, bulbGlow: 0.55, sconceGlow: 0.42, vignette: 0.5, moonlightAlpha: 0.13)

  static let day = Palette(
    wallTop: "#F3E6D2", wallBottom: "#EAD9C0", panel: "#E2CFB1", beam: "#B58D66", roof: "#D8B88F", floorTop: "#DDC09A",
    floorBottom: "#C9A47A", skyTop: "#8FB7DC", skyBottom: "#F7D9B0", moon: "#FFF3CF", hill: "#A7B89A",
    curtainEdge: "#E9DFD0", curtainMid: "#F8F1E5", stem: "#6F8C78", leafA: "#7FA890", leafB: "#5F8A74", vase: "#FFFFFF",
    bulb: "#FFD58A", picture: "#F9F3E8", bookA: "#9C7BB0", bookB: "#D29A5C", bookC: "#6F9C85", rug: "#E6D2B5",
    rugStripe: "#C7A27C", wood: "#A9794F", woodDark: "#8F6440", mattress: "#FBF5EA", pillow: "#FFFFFF",
    duvetTop: "#95ABCA", duvetBottom: "#6680A6", fold: "#F5ECDD", dumbbell: "#4A5166", shoe: "#C46C4A",
    moonlight: "#FFF6DC", slat: "#C79C72", slatGap: "#9A7049", led: "#FFF1D2", brass: "#C99A4E", throwA: "#C46C4A",
    throwB: "#F6E6CB", star: 0, bulbGlow: 0.4, sconceGlow: 0.3, vignette: 0.16, moonlightAlpha: 0.28)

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

  /// The still room: mountains behind the glass wall, bed, floor. The sky itself is in `tall`, under `sky(t:)`.
  ///
  /// Từ 24/12 (Kiệt: phòng ngủ "chưa đủ ấn tượng"): cả đầu hồi là vách kính nhìn ra núi. Lớp này để TRỐNG phần trời, trời
  /// vẽ ở `tall`, còn trăng, cực quang và mây động ở `sky`.
  public static func back(light: Bool, reach: Double = 0) -> [KoaRender.Element] {
    let c = light ? day : night
    let reach = brim(reach), left = -reach, right = 390 + reach, wide = 390 + 2 * reach
    let defs = Element(
      "Defs",
      kids: [
        linear("bedSlat", [(0, c.slat), (1, c.woodDark)]),
        glow("bedLed", c.led, light ? 0.5 : 0.4), linear("bedHead", [(0, c.duvetTop), (1, c.duvetBottom)]),
        linear("bedPillow", [(0, c.pillow), (1, c.fold)]),
              glow("bedShadow", "#000000", light ? 0.42 : 0.75, from: 0.35), glow("bedUnder", c.led, light ? 0 : 0.55),
      ] + floorGradients(c, light: light) + KoaVista.gradients(light: light))
    var out: [Element] = [defs] + KoaVista.mountains(light: light, left: left, right: right)
    // vệt kính rất nhạt
    out += [path("M86 297L150 70H176L112 297Z", "#FFFFFF", opacity: 0.035), path("M214 297L262 126H272L224 297Z", "#FFFFFF", opacity: 0.03)]
    // chân tường ốp gỗ dưới vách kính
    out.append(rect(left, 300, wide, 66, c.panel))
    let boards = (reach / 64).rounded(.up) * 64
    for x in stride(from: 10.0 - boards, to: right, by: 64) {
      out += [rect(x, 311, 52, 42, "#000000", r: 2.5, opacity: 0.12), line("M\(x + 2) 352.4H\(x + 50)", "#FFFFFF", width: 0.9, opacity: light ? 0.5 : 0.08)]
    }
    // bệ cửa sâu, hắt sáng của trời
    out += [
      rect(left, 294, wide, 9, c.beam), rect(left, 294, wide, 1.6, light ? "#FFFFFF" : c.moonlight, opacity: light ? 0.5 : 0.35),
      rect(left, 303, wide, 5, "#000000", opacity: 0.18),
    ]
    out += headwall(c, left: left) + scope(c)
    // mái dốc; màn rộng thì mái đi tiếp tới mép màn, phần quá chân tường bị sàn đè lên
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
    out += [line("M\(left) \(eave)L78 0", c.beam, width: 10), line("M\(right) \(eave)L312 0", c.beam, width: 10)]
    out += floor(c, left: left, right: right, wide: wide) + rug(c) + floorLight()
    // chân tường, và bóng của nó trên sàn
    out += [rect(left, 360, wide, 7, c.beam), rect(left, 360, wide, 1.3, "#FFFFFF", opacity: 0.12), rect(left, 367, wide, 6, "#000000", opacity: 0.14)]
    out += bed(c)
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

  /// Điểm tụ của sàn trùng mép xa của hồ sau kính, nên sàn và cảnh ngoài cùng một góc nhìn.
  static let horizon = 232.0
  /// Bề ngang ở độ sâu `y` so với bề ngang gốc (1 = tại y 451).
  static func spread(_ y: Double) -> Double { (y - horizon) / 219 }

  /// Floorboards from the wall to far below the scene, in one perspective. `tall` and `back` both draw this same floor, so
  /// the seam where one fades into the other cannot show.
  ///
  /// Trước 24/12 hai lớp có hai độ chụm khác nhau nên đường ván gãy ngay dưới giường.
  static func floor(_ c: Palette, left: Double, right: Double, wide: Double) -> [Element] {
    var out: [Element] = [rect(left, 364, wide, 536, "url(#bedFloor)")]
    let lane = 27.0, near = 1 / (900 - horizon), far = 1 / (364 - horizon), long = 0.0019
    let reach = max(195 - left, right - 195) / spread(364)
    let count = Int((reach / lane).rounded(.up))
    func x(_ i: Int, _ y: Double) -> Double { 195 + (Double(i) * lane - lane / 2) * spread(y) }
    func hash(_ a: Int, _ b: Int) -> Int { abs((a &* 73_856_093) ^ (b &* 19_349_663)) % 7 }
    for i in -count...count {
      out.append(line("M\(x(i, 364)) 364L\(x(i, 900)) 900", "#000000", width: 0.9, opacity: 0.2))
      // mỗi tấm ván dài bằng nhau ngoài đời, nên càng gần máy càng dài
      var z = far + long * Double(hash(i, 3)) / 7, n = 0
      while z > near {
        let a = max(364, horizon + 1 / z), b = min(900, horizon + 1 / max(z - long, near))
        let tone = hash(i, n + 11)
        if tone < 5 {
          let d = "M\(x(i, a)) \(a)H\(x(i + 1, a))L\(x(i + 1, b)) \(b)H\(x(i, b))Z"
          out.append(path(d, tone < 2 ? "#FFFFFF" : "#000000", opacity: [0.05, 0.025, 0.03, 0.05, 0.075][tone]))
        }
        if a > 366 { out.append(line("M\(x(i, a)) \(a)H\(x(i + 1, a))", "#000000", width: 0.9, opacity: 0.22)) }
        z -= long
        n += 1
      }
    }
    return out
  }

  static func floorGradients(_ c: Palette, light: Bool) -> [Element] {
    [
      linear("bedFloor", [(0, c.floorTop), (0.3, c.floorBottom), (1, c.floorBottom)]),
      Element(
        "LinearGradient", ["id": .string("bedFloorLight"), "x1": .number(0), "y1": .number(0), "x2": .number(0), "y2": .number(1)],
        kids: [(0.0, light ? 0.15 : 0.085), (0.4, light ? 0.09 : 0.05), (1, 0)].map {
          Element("Stop", ["offset": .number($0.0), "stopColor": .string(c.moonlight), "stopOpacity": .number($0.1)])
        }),
    ]
  }

  /// Ánh trời đổ qua hai ô kính xuống sàn, theo đúng độ chụm của sàn.
  static func floorLight() -> [Element] {
    func at(_ x: Double, _ y: Double) -> Double { 195 + (x - 195) * spread(y) }
    // mỗi ô bốn lớp hẹp dần nên mép vệt sáng mềm, không cần làm nhoè
    return [(-70.0, 56.0), (204, 338), (350, 470)].flatMap { a, b in
      stride(from: 0.0, to: 28, by: 7).map { inset in
        path("M\(at(a + inset, 370)) 370H\(at(b - inset, 370))L\(at(b - inset * 1.6 - 34, 640)) 640H\(at(a + inset * 1.6 - 34, 640))Z", "url(#bedFloorLight)")
      }
    }
  }

  /// The moving parts inside the room: frame of the glass wall, curtains, plant, lights, lamp, dust, "z".
  ///
  /// Khung kính vẽ ở đây (không ở `tall`) vì trời động (`sky`) nằm dưới khung.
  public static func live(t: Double, light: Bool, zzz: Bool, lamp: Bool = true) -> [KoaRender.Element] {
    let c = light ? day : night
    let defs = Element(
      "Defs",
      kids: [
        linear(
          "bedCurtain", [(0, c.curtainEdge), (0.18, c.curtainMid), (0.36, c.curtainEdge), (0.58, c.curtainMid), (0.76, c.curtainEdge), (1, c.curtainMid)],
          horizontal: true),
        glow("bedBulb", "#FFC978", c.bulbGlow), glow("bedSconce", "#FFB95E", c.sconceGlow),
      ])
    let plant = Element("G", matrix: [1, 0, 0, 1, -72, 21], kids: vase(c, t))
    return [defs] + frame(c) + curtains(c, t) + [plant] + lights(c, t, on: lamp) + sconce(c, t, on: lamp) + (lamp ? wings(light, t) : []) + motes(c, t)
      + (zzz ? snore(c, t) : [])
  }

  /// Khung gỗ của vách kính: xà ngang, trụ giữa, hai thanh chống, hai đố dưới.
  static func frame(_ c: Palette) -> [Element] {
    [
      line("M62 14V236M330 16V294", c.beam, width: 4.4), line("M195 -122V294", c.beam, width: 6.6), line("M193 -52L142 -10M197 -52L248 -10", c.beam, width: 6),
      line("M192.4 -112V-16M192.4 0V294M60.4 16V236M328.4 18V294", "#FFFFFF", width: 0.9, opacity: 0.16),
      rect(82, -16, 226, 16, c.beam, r: 1.5), rect(84, -15, 222, 1.6, "#FFFFFF", opacity: 0.14), rect(82, -4, 226, 4, "#000000", opacity: 0.16),
      rect(188, -13, 14, 9, c.woodDark, r: 1.5),
    ]
  }

  /// Hai rèm lanh vén sát mép, chừa cả vách kính.
  static func curtains(_ c: Palette, _ t: Double) -> [Element] {
    let a = 2.6 * sin(t * 0.47), b = 2.6 * sin(t * 0.47 - 0.8)
    return [
      path("M-4 92L34 52C35 100 30 150 16 186C\(22 + a / 2) 206 \(24 + a) 222 \(22 + a) 236H-4Z", "url(#bedCurtain)"),
      path("M394 92L352 48C351 104 356 158 372 196C\(364 + b / 2) 232 \(360 + b) 296 \(358 + b) 356C\(366 + b) 360 \(380 + b) 360 394 358Z", "url(#bedCurtain)"),
      line("M10 82C12 120 10 156 4 184M23 68C24 110 20 154 10 185", "#000000", width: 1.2, opacity: 0.1),
      line("M364 64C363 112 368 158 378 194M378 78C378 118 380 160 386 192", "#000000", width: 1.2, opacity: 0.1),
      line("M-4 187Q8 192 19 185", c.brass, width: 3.4), line("M369 195Q380 201 394 196", c.brass, width: 3.4),
    ]
  }


  /// Đêm: sao băng mỗi ~23 giây. Ngày: chim bay ngang.
  static func flyby(_ c: Palette, _ t: Double) -> [Element] {
    if c.star > 0 {
      let u = t.truncatingRemainder(dividingBy: 23) / 0.9
      guard u < 1 else { return [] }
      let x = 176 - 90 * u, y = 34 + 44 * u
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

  /// Kính thiên văn trên chân ba, hướng lên đỉnh núi.
  static func scope(_ c: Palette) -> [Element] {
    [
      line("M288 268L268 372M288 268L290 372M288 268L310 372", c.woodDark, width: 3.4), line("M288 268L268 372M288 268L310 372", "#FFFFFF", width: 0.8, opacity: 0.12),
      line("M279 318H299", c.brass, width: 1.6), rect(284, 258, 8, 13, c.dumbbell, r: 2),
      place(288, 254, degrees: 70, [
        rect(-40, -7, 52, 14, c.throwB, r: 3), rect(-40, -7, 52, 4, "#FFFFFF", r: 2, opacity: 0.25), rect(-48, -8.6, 11, 17.2, c.brass, r: 2.5),
        rect(-20, -7.6, 4, 15.2, c.brass), rect(11, -5, 14, 10, c.dumbbell, r: 1.5), rect(24, -3.4, 7, 6.8, c.brass, r: 1.5),
      ]),
    ]
  }

  /// Thảm dệt hình chữ nhật nằm theo độ chụm của sàn, sọc cùng màu khăn phủ giường.
  static func rug(_ c: Palette) -> [Element] {
    func x(_ v: Double, _ y: Double) -> Double { 195 + v * spread(y) }
    func band(_ a: Double, _ b: Double, _ fill: String, _ alpha: Double? = nil, half: Double = 166) -> Element {
      path("M\(x(-half, a)) \(a)H\(x(half, a))L\(x(half, b)) \(b)H\(x(-half, b))Z", fill, opacity: alpha)
    }
    var out: [Element] = [band(410, 475, "#000000", 0.22, half: 168)]
    // tua hai đầu
    for y in stride(from: 411.0, to: 471, by: 4) {
      out.append(line("M\(x(-166, y)) \(y)L\(x(-173, y)) \(y + 1)M\(x(166, y)) \(y)L\(x(173, y)) \(y + 1)", c.rug, width: 1.5))
    }
    out += [
      band(408, 472, c.rug), band(456, 460, c.throwA, 0.75), band(462, 463.6, c.rugStripe, 0.7), band(451, 452.4, c.rugStripe, 0.7), band(470, 472.6, "#000000", 0.2),
    ]
    // hai dải đầu thảm
    for (a, b, fill, alpha) in [(-156.0, -150.0, c.rugStripe, 0.55), (-146, -143, c.throwA, 0.6), (143, 146, c.throwA, 0.6), (150, 156, c.rugStripe, 0.55)] {
      out.append(path("M\(x(a, 408)) 408H\(x(b, 408))L\(x(b, 472)) 472H\(x(a, 472))Z", fill, opacity: alpha))
    }
    return out
  }

  /// A low oak platform bed seen from the side: padded headboard in profile, thick mattress, recessed base with a warm
  /// light strip like the headwall's.
  ///
  /// Giường bục nhìn ngang. Trước 24/12 đầu và chân giường vẽ như nhìn thẳng (hai tấm vòm) nên lạc với phần còn lại.
  static func bed(_ c: Palette) -> [Element] {
    [
      ellipse(170, 432, 176, 17, "url(#bedShadow)"),
      // chân bục lùi vào trong, đèn hắt xuống thảm
      rect(44, 418, 250, 14, c.woodDark, r: 2), rect(44, 418, 250, 14, "#000000", r: 2, opacity: 0.35), ellipse(166, 432, 142, 9, "url(#bedUnder)"),
      // thành giường
      rect(26, 396, 284, 26, c.wood, r: 3), rect(28, 396, 280, 2, "#FFFFFF", r: 1, opacity: 0.18), rect(28, 415, 278, 7, "#000000", r: 3, opacity: 0.16),
      line("M60 406H118M150 410H232M250 404H300", "#000000", width: 0.8, opacity: 0.1),
      // chân giường thấp
      rect(303, 374, 13, 50, c.wood, r: 4), rect(303, 374, 3, 50, "#000000", r: 1.5, opacity: 0.12), rect(304.5, 374, 10, 2, "#FFFFFF", r: 1, opacity: 0.18),
      // đầu giường nhìn nghiêng: ván gỗ hơi ngả, đệm tựa liền một tấm
      path("M18 306C17 299 21 295 27 295C33 295 36 299 36.6 305L42 424H22Z", c.wood), path("M18 306C17 299 21 295 27 295L26 424H22Z", "#FFFFFF", opacity: 0.07),
      path("M36 309C36 303 40 300.6 44 301.6C49 303 50.6 306 51 311L56.6 384H42.4Z", "url(#bedHead)"),
      line("M42.4 305.6C46 304.6 48 307 48.4 311L50 334", "#FFFFFF", width: 1.5, opacity: 0.26),
      line("M38.2 332C43 334 48 334 52.4 332M40.4 358C45 360 50 360 54.4 358", "#000000", width: 1.3, opacity: 0.22),
      // nệm dày, viền chỉ hai mép
      rect(46, 364, 258, 34, c.mattress, r: 11), line("M54 372H298M54 390H298", "#000000", width: 1, opacity: 0.1), rect(50, 388, 250, 9, "#000000", r: 4, opacity: 0.08),
      // hai gối, có viền chỉ
      path("M54 348C50 336 60 328 78 330H106C124 328 134 334 131 348C133 362 124 368 106 366H78C60 368 51 362 54 348Z", c.fold),
      path("M52 358C48 344 60 337 82 339H114C136 337 146 344 143 358C145 371 134 377 114 375H82C60 377 49 371 52 358Z", "url(#bedPillow)"),
      line("M58 359C56 349 65 343 82 344H114C130 343 139 348 138 358", "#000000", width: 1, opacity: 0.07),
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
    for (y, k) in [(4.0, 0.13), (36, 0.11), (66, 0.09)] {
      quilt.append(line("M124 \(406 + y * 0.3)C140 \(368 + y * 0.72) 152 \(342 + y) 174 \(337 + y)C200 \(333 + y) 220 \(354 + y * 0.8) 246 \(363 + y * 0.72)C276 \(371 + y * 0.6) 296 \(376 + y * 0.6) 310 \(388 + y * 0.5)", "#000000", width: 1.5, opacity: k))
      quilt.append(line("M126 \(409 + y * 0.3)C142 \(371 + y * 0.72) 153 \(345 + y) 175 \(340 + y)C200 \(336 + y) 220 \(357 + y * 0.8) 246 \(366 + y * 0.72)C276 \(374 + y * 0.6) 296 \(379 + y * 0.6) 310 \(391 + y * 0.5)", "#FFFFFF", width: 1.6, opacity: 0.09))
    }
    for (a, b) in [(178.0, 172.0), (216, 218)] {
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
    // mép chăn lật ra chạy dọc từ vai Koa xuống cạnh giường, viền chỉ màu khăn
    out += [
      path("M170 316.4C147 322 137 352 131 383C127 391 116 392 116 401V417C116 422 120 424 127 424C133 425 138 425 143 424C141 412 143 401 148 390C153 360 163 334 186 321C181 317 176 315.4 170 316.4Z", c.fold),
      line("M181 322.6C160 335 149 361 144 390C139 401 137 412 138.6 424", c.throwA, width: 1.5, opacity: 0.8),
      line("M187 321.6C164 334 154 360 149 390C144 401 142 412 144 424", "#000000", width: 1.6, opacity: 0.14),
      line("M126 394C122 404 122 414 124 422M133 388C129 400 129 412 131 422", "#000000", width: 1, opacity: 0.08),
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
      line("M24 296L27.4 313M33 296L30.6 313", c.throwA, width: 3.6), path("M22 297C22 292 35 292 35 297Z", c.throwA),
      ellipse(29, 318, 7, 7, c.brass), ellipse(29, 318, 5, 5, "#F2D28C"), path("M29 314L32 321.4H30.4L29 317.6L27.6 321.4H26Z", c.woodDark),
    ]
    // đôi dép cạnh giường
    for (x, y) in [(262.0, 446.0), (287, 450)] {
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
    let fade = Element(
      "LinearGradient", ["id": .string("bedMoon"), "x1": .number(0), "y1": .number(0), "x2": .number(0), "y2": .number(1)],
      kids: [(0.0, 0.0), (0.3, c.moonlightAlpha), (1, 0)].map {
        Element("Stop", ["offset": .number($0.0), "stopColor": .string(c.moonlight), "stopOpacity": .number($0.1)])
      })
    return [
      Element("Defs", kids: [fade]), path("M206 350H244L222 414H184Z", "url(#bedMoon)"), path("M252 356H290L268 414H230Z", "url(#bedMoon)"),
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
