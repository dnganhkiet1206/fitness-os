import Foundation

/// Tall (portrait) studio room.
///
/// Phòng tập khung dọc (01/11, Kiệt duyệt mock `https://claude.ai/artifact/FQ31MadePEtWGxpfDVKwqz`).
/// Vẽ mới phần lớn của căn phòng: tường, cửa sổ vòm, trời, thành phố, đèn thả, sàn, bảng hiệu lớn.
/// Cùng toạ độ với `StudioScene` (y âm là phần tường cao hơn tranh gốc), nên Koa, bản đồ phòng, kệ,
/// cây, bục, bảng số giữ nguyên chỗ. Đồ phòng đã mua ở cửa sổ / đèn thì giữ món ấy.
public enum StudioTall {
  typealias Element = KoaRender.Element

  /// Một lớp của phần vẽ mới.
  public struct Layer: Sendable, Identifiable {
    public let id: String
    public let plane: KoaParallax.Plane
  }

  public static let layers = [
    Layer(id: "sky", plane: .sky), Layer(id: "city", plane: .city), Layer(id: "wall", plane: .wall),
    Layer(id: "floor", plane: .wall), Layer(id: "sides", plane: .props), Layer(id: "cone", plane: .lamp),
    Layer(id: "lamp", plane: .lamp),
  ]

  /// The room on screens wider than a phone (iPad, an open iPhone Duo).
  ///
  /// The picture was drawn for a tall phone, so it keeps that shape in the middle and the wall, the windows and the
  /// floor are drawn on for `reach` more room units on each side. A phone always gets `reach` 0 and the very same room.
  ///
  /// Phòng trên màn rộng hơn điện thoại (Kiệt 22/12/2026: "làm luôn cho ipad và iphone duo"). Tranh vẽ cho khung dọc nên
  /// giữ nguyên tỉ lệ ở giữa; tường, cửa sổ, sàn vẽ tiếp `reach` đơn vị phòng ra mỗi bên. Điện thoại luôn là 0.
  public enum Wide {
    /// Bề ngang so với chiều cao của chiếc iPhone "bè" nhất (SE phóng to màn hình, 320 × 568): tới đây tranh luôn rộng bằng màn.
    public static let phone = 0.564
    /// Màn rộng hẳn: tranh thu lại một chút để thấy trọn bảng hiệu, chụp đèn và vòm cửa sổ.
    public static let roomy = 0.5
    /// Từ `phone` tới `phone + blend` tỉ lệ đổi dần, để kéo cỡ cửa sổ trên iPad không có bước nhảy.
    static let blend = 0.1
    /// Khoảng cách giữa hai ô cửa (ô 162 + mảng tường 60). Bảng hiệu treo đúng chỗ của ô bên trái liền kề.
    static let bay = 222.0

    /// Bề ngang của tranh trên màn `width` × `height`.
    public static func scene(width: Double, height: Double) -> Double {
      guard height > 0, width > height * phone else { return width }
      let t = min(1, (width / height - phone) / blend)
      return height * (phone + (roomy - phone) * t)
    }

    /// Phần vẽ thêm mỗi bên (đơn vị phòng), làm tròn xuống bậc 10 để đổi cỡ cửa sổ không dựng lại tranh ở từng điểm.
    public static func reach(width: Double, height: Double) -> Double {
      let scene = scene(width: width, height: height)
      guard scene > 0, width > scene + 0.5 else { return 0 }
      return ((width / scene - 1) * StudioScene.width / 2 / 10).rounded(.down) * 10
    }

    /// Các ô cửa thêm: dời bao nhiêu so với ô chính. Chỉ ô nào nằm trọn trong tường. Cửa sổ đã mua là một ô riêng của
    /// Koa nên không nhân lên (hai mặt trăng cạnh nhau).
    public static func bays(_ o: StudioScene.Options, reach: Double) -> [Double] {
      guard o.decor["window"] == nil else { return [] }
      let left = -reach + 24, right = StudioScene.width + reach - 24
      return [-3.0, -2, 1, 2, 3].map { $0 * bay }.filter { arch.x + $0 >= left && arch.x + arch.w + $0 <= right }
    }

    /// Cột tường giữa các ô.
    static func columns(reach: Double) -> [Double] {
      guard reach > 0 else { return [] }
      return [-3.0, -2, 0, 1, 2].map { arch.x + arch.w + 30 + $0 * bay }.filter { $0 > -reach + 12 && $0 < StudioScene.width + reach - 12 }
    }
  }

  /// Phần tử tranh gốc được thay. `Defs` luôn giữ vì phần còn lại vẫn trỏ tới.
  public static func omit(_ o: StudioScene.Options) -> Set<Int> {
    var out = Set(0...24).union(95...95).union(97...107)
    // Phòng khung dọc vẽ cửa sổ / đèn của chính nó; món đã mua được đặt lại theo khung dọc (`boughtWindow`,
    // `boughtLamp`, #799-B, Kiệt duyệt mock 23/11) — tranh cửa sổ / đèn của phòng cũ luôn bỏ.
    out.formUnion(25...64)
    out.formUnion(108...131)
    return out.filter { StudioScene.template[$0]["t"]?.stringValue != "Defs" }
  }

  typealias Ink = RoomLook.Theme

  /// Cây phần tử của một lớp. `reach`: xem `Wide`.
  public static func tree(_ o: StudioScene.Options, layer id: String, reach: Double = 0) -> [KoaRender.Element] {
    let c = RoomLook.theme(o)
    switch id {
    case "sky": return boughtWindow(o) ?? sky(c, bays: Wide.bays(o, reach: reach))
    case "city": return o.decor["window"] != nil ? [] : city(c, bays: Wide.bays(o, reach: reach))
    case "wall": return wall(o, c, reach: reach)
    case "floor": return floor(o, c, reach: reach)
    case "sides": return sides(o, reach: reach)
    case "cone": return cone(o, c)
    case "lamp": return lamp(o, c)
    default: return []
    }
  }

  /// Cửa sổ đã mua (#799-B): CẢNH của món (trời, trăng, núi / biển…) thay trời + toà nhà trong ô cửa vòm. Trời giãn
  /// kín ô, cảnh giữ tỉ lệ và chạm bậu; khung vòm, song, bậu của phòng giữ nguyên. Trước đây tranh cửa sổ của
  /// phòng cũ vẽ đúng cỡ / chỗ cũ — một ô nhỏ đè lên góc ô cửa vòm.
  static func boughtWindow(_ o: StudioScene.Options) -> [Element]? {
    guard let id = o.decor["window"], let v = StudioScene.decorData.variants["window.\(id)"] else { return nil }
    var o = o
    o.scenery = true
    let skin = StudioScene.skin(o), c = RoomLook.theme(o)
    var defs: [Element] = [], glass: Element?, inner: Element?
    for n in v {
      let t = n["t"]?.stringValue ?? ""
      if t == "Defs" { if let e = StudioScene.element(n, o, skin) { defs.append(e) } }
      if t == "Rect", (n["p"]?["fill"]?.stringValue ?? "").hasPrefix("url(#decor"), glass == nil { glass = StudioScene.element(n, o, skin) }
      // biển (thời tiết, Kiệt duyệt 23/11): vệt trăng và gợn sóng vẽ động theo phối cảnh (`StudioWeather`), bỏ bản
      // tĩnh của tranh — lọc trên dữ liệu gốc, TRƯỚC khi đổi màu ban ngày (Devin #1005)
      if t == "G", n["p"]?["clipPath"] != nil {
        let view = id == "ocean" ? Self.withoutSeaGlint(n) : n
        inner = StudioScene.element(o.light ? Self.byDay(view) : view, o, skin)
      }
    }
    guard var glass, let inner else { return nil }
    glass.props["rx"] = .number(0)
    // ô kính gốc 278…361 × 101…206 → ô cửa vòm 206…368 × −151…160: trời giãn kín, cảnh giữ tỉ lệ, chạm bậu
    let sx = 162.0 / 83, sy = 311.0 / 105
    let u = 162.0 / 83
    // ban ngày: mặt trời thay trăng lưỡi liềm (cùng chỗ)
    let sunY = id == "ocean" ? 0.0 : -8.0
    let sun = !o.light ? [] : [
      KoaBedroom.ellipse(oceanMoonX, sunY, 34, 34, c.moon, opacity: 0.3), KoaBedroom.ellipse(oceanMoonX, sunY, 17, 17, c.moon),
    ]
    // trời của tranh có đoạn trong suốt: trời của chủ đề phòng ở dưới nên cảnh hợp với phòng
    return [Element("Defs", kids: [KoaBedroom.linear("tallSky", c.sky)]), KoaBedroom.rect(170, -180, 240, 360, "url(#tallSky)")] + defs + [
      Element("G", matrix: [sx, 0, 0, sy, 206 - 278 * sx, -151 - 101 * sy], kids: [glass]),
    ] + sun + [
      Element("G", matrix: [u, 0, 0, u, 206 - 278 * u, 160 - 206 * u], kids: [inner]),
    ]
  }

  /// Bỏ sao và trăng của tranh đêm.
  static func byDay(_ n: JSONValue) -> JSONValue {
    guard case .object(var g) = n, case .array(let kids)? = g["k"] else { return n }
    g["k"] = .array(kids.filter { k in
      let p = k["p"]
      if k["t"]?.stringValue == "Circle", p?["fill"]?.stringValue == "#FFFFFF" { return false }
      return p?["d"]?.stringValue?.hasPrefix("$moon") != true
    })
    return .object(g)
  }

  /// Ô cửa vòm trong toạ độ phòng: x 206…368, y −151…160 (bậu ở y 160).
  public static let arch = (x: 206.0, y: -151.0, w: 162.0, h: 311.0)
  /// Cảnh biển đã mua: mặt nước (y 168 của tranh) và trăng (x 343) sau khi giãn vào ô cửa vòm.
  public static let oceanHorizon = 160 + (168 - 206) * 162.0 / 83
  public static let oceanMoonX = 206 + (343 - 278) * 162.0 / 83

  /// Vệt trăng tĩnh (dải vàng cao 1,4) và gợn sóng tĩnh (nét tím ngang dài 10) của tranh biển, theo dữ liệu gốc.
  /// Đèn hải đăng và tia sáng cùng màu vàng nhưng khác hình, nên được giữ (Devin #1005).
  static func isStaticSeaGlint(_ n: JSONValue) -> Bool {
    let t = n["t"]?.stringValue, p = n["p"]
    if t == "Rect", p?["fill"]?.stringValue == "#FFC24D", p?["height"]?.doubleValue == 1.4 { return true }
    if t == "Path", p?["stroke"]?.stringValue == "#8F83FF", p?["d"]?.stringValue?.hasSuffix(" l 10 0") == true { return true }
    return false
  }

  static func withoutSeaGlint(_ n: JSONValue) -> JSONValue {
    guard case .object(var g) = n, case .array(let kids)? = g["k"] else { return n }
    g["k"] = .array(kids.filter { !isStaticSeaGlint($0) })
    return .object(g)
  }

  static func sky(_ c: Ink, bays: [Double] = []) -> [Element] {
    var out: [Element] = [Element("Defs", kids: [KoaBedroom.linear("tallSky", c.sky)])]
    for dx in bays {
      out.append(KoaBedroom.rect(170 + dx, -180, 240, 360, "url(#tallSky)"))
      guard c.stars else { continue }
      for (x, y, r) in [(228.0, -52.0, 1.3), (262, -104, 1.6), (316, -70, 1.1), (342, -26, 1.5), (300, 8, 1.2)] {
        out.append(KoaBedroom.ellipse(x + dx, y, r, r, "#FFFFFF", opacity: 0.8))
      }
    }
    out += [
      KoaBedroom.rect(170, -180, 240, 360, "url(#tallSky)"),
      KoaBedroom.ellipse(248, -28, 22, 22, c.moon),
    ]
    if c.stars {
      for (x, y, r) in [(236.0, -96.0, 1.6), (262, -44, 1.2), (352, -14, 1.5), (226, -8, 1.1), (290, -128, 1.3), (346, 26, 1.1)] {
        out.append(KoaBedroom.ellipse(x, y, r, r, "#FFFFFF", opacity: 0.85))
      }
    }
    return out
  }

  static func city(_ c: Ink, bays: [Double] = []) -> [Element] {
    var out: [Element] = []
    // dãy nhà xa, mờ trong sương: cửa sổ có hai lớp chiều sâu thay vì một dải bóng đen
    func ridge(_ dx: Double) {
      for (x, h, w) in [(190.0, 96.0, 26.0), (214, 138, 20), (240, 104, 30), (272, 176, 22), (300, 128, 26), (330, 160, 20), (352, 112, 30)] {
        out.append(KoaBedroom.rect(x + dx, 160 - h, w, h + 20, c.far, opacity: 0.55))
      }
    }
    for dx in [0] + bays { ridge(dx) }
    func block(_ x: Double, _ h: Double, _ w: Double) {
      out.append(KoaBedroom.rect(x, 160 - h, w, h + 20, c.city))
      for i in 0..<Int(h / 22) where (abs(Int(x)) + i) % 3 != 0 {
        out.append(KoaBedroom.rect(x + 6 + Double(i % 2) * 11, 160 - h + 10 + Double(i) * 20, 5, 7, c.lit, opacity: 0.9))
      }
    }
    for (x, h, w) in [(196.0, 74.0, 30.0), (228, 120, 28), (258, 60, 24), (284, 150, 34), (320, 88, 26), (348, 118, 34)] { block(x, h, w) }
    // các ô thêm: cùng thành phố nhưng khác nhà, không lặp lại ô chính
    for (i, dx) in bays.enumerated() {
      let homes = i.isMultiple(of: 2)
        ? [(198.0, 104.0, 28.0), (230, 66, 26), (258, 138, 32), (294, 82, 24), (322, 52, 22), (346, 96, 34)]
        : [(194.0, 58.0, 26.0), (224, 92, 30), (258, 168, 30), (292, 110, 28), (324, 70, 28), (354, 134, 30)]
      for (x, h, w) in homes { block(x + dx, h, w) }
    }
    return out
  }

  static func wall(_ o: StudioScene.Options, _ c: Ink, reach: Double = 0) -> [Element] {
    let skin = StudioScene.skin(o)
    let left = -60 - reach, wide = 510 + 2 * reach, bays = [0] + Wide.bays(o, reach: reach)
    func hole(_ dx: Double) -> String { "M\(206 + dx) 160V-70A81 81 0 0 1 \(368 + dx) -70V160Z" }
    let solid = Element(
      "Path",
      [
        "d": .string("M\(left) -340H\(left + wide)V372H\(left)Z" + bays.map(hole).joined()), "fill": .string("url(#tallWall)"),
        "fillRule": .string("evenodd"),
      ])
    var out: [Element] = [
      Element(
        "Defs",
        kids: [
          KoaBedroom.linear("tallWall", [(0, skin.wall.0), (1, skin.wall.1)]),
          fade("tallSlatShade", "#000000", o.light ? 0.16 : 0.42, 0),
          KoaBedroom.glow("tallWash", c.led, o.light ? 0.3 : 0.34),
        ]),
      solid,
    ]
    out += slats(o, c)
    // cột tường ngăn các ô (chỉ có trên màn rộng): thân cột, mặt bên khuất sáng
    for x in Wide.columns(reach: reach) where x < -40 || x > 185 {
      out += [
        KoaBedroom.rect(x - 11, -340, 22, 640, c.rail, opacity: 0.35),
        KoaBedroom.rect(x + 5, -340, 6, 640, "#000000", opacity: 0.12),
      ]
    }
    for dx in bays { out += window(o, c, dx) }
    // ốp chân tường: khung nổi, mép trên bắt sáng
    out += [
      KoaBedroom.rect(left, 300, wide, 62, c.panel), KoaBedroom.rect(left, 297, wide, 6, c.rail),
      KoaBedroom.rect(left, 297, wide, 1.4, "#FFFFFF", opacity: o.light ? 0.5 : 0.16),
      KoaBedroom.rect(left, 303, wide, 5, "#000000", opacity: o.light ? 0.08 : 0.2),
    ]
    for x in stride(from: -40.0 - (reach / 62).rounded(.up) * 62, to: 440 + reach, by: 62) {
      out += [
        KoaBedroom.rect(x, 313, 50, 38, "#000000", r: 2.5, opacity: o.light ? 0.06 : 0.16),
        KoaBedroom.line("M\(x + 1) 350.4H\(x + 49)", "#FFFFFF", width: 1, opacity: o.light ? 0.6 : 0.09),
      ]
    }
    out += sign(o, c)
    return out + dust(o, layer: "wall", skin: skin)
  }

  /// Màu chuyển dọc từ `a` tới `b` độ đậm của cùng một màu.
  static func fade(_ id: String, _ colour: String, _ a: Double, _ b: Double) -> Element {
    Element(
      "LinearGradient", ["id": .string(id), "x1": .number(0), "y1": .number(0), "x2": .number(0), "y2": .number(1)],
      kids: [
        Element("Stop", ["offset": .number(0), "stopColor": .string(colour), "stopOpacity": .number(a)]),
        Element("Stop", ["offset": .number(1), "stopColor": .string(colour), "stopOpacity": .number(b)]),
      ])
  }

  /// The feature wall behind the sign: vertical wooden slats closed by a strip of light.
  ///
  /// Vách nan gỗ sau bảng hiệu (23/12), khép bằng một dải đèn dọc: chỗ treo logo nổi khối và phần tường trái thôi trống.
  static func slats(_ o: StudioScene.Options, _ c: Ink) -> [Element] {
    let from = -32.0, to = 178.0
    var out = [KoaBedroom.rect(from, -340, to - from, 640, c.gap)]
    for x in stride(from: from, to: to - 4, by: 14) {
      out += [
        KoaBedroom.rect(x, -340, 10, 640, c.slat),
        KoaBedroom.rect(x, -340, 1.6, 640, "#FFFFFF", opacity: o.light ? 0.4 : 0.1),
        KoaBedroom.rect(x + 7.4, -340, 2.6, 640, "#000000", opacity: o.light ? 0.08 : 0.2),
      ]
    }
    out += [
      KoaBedroom.rect(from, -340, to - from, 300, "url(#tallSlatShade)"),
      KoaBedroom.ellipse(to + 2, 60, 46, 330, "url(#tallWash)"),
      KoaBedroom.rect(to, -340, 4, 640, c.led, opacity: o.light ? 0.9 : 1),
      KoaBedroom.rect(to + 1.2, -340, 1.4, 640, "#FFFFFF", opacity: 0.75),
    ]
    return out
  }

  /// Ô cửa vòm: khung kim loại mảnh chia ô, kính loé hai vệt, bậu gỗ có bóng.
  static func window(_ o: StudioScene.Options, _ c: Ink, _ dx: Double) -> [Element] {
    let hole = "M\(206 + dx) 160V-70A81 81 0 0 1 \(368 + dx) -70V160Z"
    func moved(_ d: String) -> Element { Element("G", matrix: [1, 0, 0, 1, dx, 0], kids: [KoaBedroom.path(d, "#FFFFFF", opacity: o.light ? 0.2 : 0.06)]) }
    let bars = "M\(260 + dx) -146V160M\(314 + dx) -146V160M\(206 + dx) -70H\(368 + dx)M\(206 + dx) 6H\(368 + dx)M\(206 + dx) 82H\(368 + dx)"
    return [
      moved("M214 160L300 -148H322L236 160Z"), moved("M250 160L336 -128L346 -118L268 160Z"),
      // lòng khung khuất sáng, rồi khung, rồi cạnh khung bắt sáng
      KoaBedroom.line(hole, "#000000", width: 13, opacity: o.light ? 0.1 : 0.22),
      KoaBedroom.line(bars, c.frame, width: 3), KoaBedroom.line(hole, c.frame, width: 7.5),
      KoaBedroom.line("M\(203.4 + dx) 160V-70A83.6 83.6 0 0 1 \(370.6 + dx) -70V160", "#FFFFFF", width: 1, opacity: o.light ? 0.35 : 0.2),
      KoaBedroom.rect(192 + dx, 170, 190, 10, "#000000", r: 4, opacity: o.light ? 0.1 : 0.24),
      KoaBedroom.rect(192 + dx, 159, 190, 13, c.sill, r: 3.5),
      KoaBedroom.rect(194 + dx, 160, 186, 3, "#FFFFFF", r: 1.5, opacity: o.light ? 0.45 : 0.22),
    ]
  }

  /// Bụi và tơ nhện trên tường cao theo mức bụi (cộng dồn), chỉ phần của một lớp.
  static func dust(_ o: StudioScene.Options, layer: String, skin: StudioScene.Skin) -> [Element] {
    guard o.dust > 0 else { return [] }
    return (1...min(3, o.dust)).flatMap { StudioScene.decorData.tallDust["\($0)"] ?? [] }
      .filter { $0["layer"]?.stringValue == layer }
      .compactMap { StudioScene.element($0, o, skin) }
  }

  /// The app's logo in neon on a dark plate, hung on two cables. No words: nothing to translate.
  ///
  /// Bảng hiệu (23/12): logo app bằng ống neon thay ba dòng chữ. Tấm bảng giữ đúng chỗ và cỡ cũ vì cảnh hỏng / sửa bảng
  /// (`KoaRepairScene.Neon`) vẽ theo nó.
  static func sign(_ o: StudioScene.Options, _ c: Ink) -> [Element] {
    let cx = sign.x + sign.w / 2, cy = sign.y + sign.h / 2, s = 1.02
    func tube(_ props: [String: KoaScene.Value]) -> Element {
      Element("G", matrix: [s, 0, 0, s, cx, cy + 3], kids: [Element("Path", props.merging(["d": .string(RoomLook.logo), "fillRule": .string("evenodd"), "strokeLinejoin": .string("round")]) { $1 })])
    }
    return [
      Element("Defs", kids: [KoaBedroom.glow("tallNeon", c.neon, o.light ? 0.3 : 0.42)]),
      KoaBedroom.line("M46 -360V\(sign.y)M134 -360V\(sign.y)", c.frame, width: 2),
      KoaBedroom.rect(sign.x + 1, sign.y + 6, sign.w, sign.h, "#000000", r: 18, opacity: o.light ? 0.16 : 0.34),
      KoaBedroom.rect(sign.x, sign.y, sign.w, sign.h, c.plate, r: 16),
      Element(
        "Rect",
        [
          "x": .number(sign.x + 0.8), "y": .number(sign.y + 0.8), "width": .number(sign.w - 1.6), "height": .number(sign.h - 1.6),
          "rx": .number(15.2), "fill": .string("none"), "stroke": .string("#FFFFFF"), "strokeWidth": .number(1), "opacity": .number(0.16),
        ]),
      KoaBedroom.ellipse(cx, cy, 68, 54, "url(#tallNeon)"),
      tube(["fill": .string(c.neon), "opacity": .number(0.22), "stroke": .string(c.neon), "strokeWidth": .number(9)]),
      tube(["fill": .string(c.neon), "opacity": .number(0.5), "stroke": .string(c.neon), "strokeWidth": .number(3.4)]),
      tube(["fill": .string("#FFF6EC"), "stroke": .string(c.neon), "strokeWidth": .number(1.5)]),
    ]
  }

  /// Chỗ treo bảng: dưới nút quay lại, trên cây trên kệ.
  public static let sign = (x: 20.0, y: -60.0, w: 140.0, h: 112.0)

  static func floor(_ o: StudioScene.Options, _ c: Ink, reach: Double = 0) -> [Element] {
    let left = -60 - reach, wide = 510 + 2 * reach
    var out: [Element] = [
      Element(
        "Defs",
        kids: [
          KoaBedroom.linear("tallFloor", [(0, c.floor.0), (1, c.floor.1)]), KoaBedroom.glow("tallPool", c.cone, o.light ? 0.4 : 0.5),
          fade("tallFoot", "#000000", o.light ? 0.2 : 0.42, 0), fade("tallBeam", c.beam, c.beamAlpha * 2.6, 0),
        ]),
      KoaBedroom.rect(left, 360, wide, 420, "url(#tallFloor)"),
    ]
    // ván hội tụ: màn rộng thì cần thêm ván hai bên cho kín hàng sát tường
    let planks = (reach / 0.34 / 70).rounded(.up) * 70
    func onFloor(_ x: Double, _ v: Double) -> (Double, Double) {
      let top = 195 + (x - 195) * 0.34
      return (top + (x - top) * v, 362 + 418 * v)
    }
    for (i, x) in stride(from: -420.0 - planks, to: 820 + planks, by: 70).enumerated() {
      let a = onFloor(x, 0), b = onFloor(x, 1), c1 = onFloor(x + 70, 0), d = onFloor(x + 70, 1)
      // ván đậm nhạt xen nhau và mối nối so le: sàn gỗ thật, không phải mặt phẳng kẻ sọc
      if i % 3 != 0 {
        out.append(KoaBedroom.path("M\(a.0) \(a.1)L\(b.0) \(b.1)H\(d.0)L\(c1.0) \(c1.1)Z", i % 3 == 1 ? "#FFFFFF" : "#000000", opacity: i % 3 == 1 ? 0.035 : 0.05))
      }
      out.append(KoaBedroom.line("M\(a.0) \(a.1)L\(b.0) \(b.1)", c.plank, width: 1.2, opacity: 0.4))
      for v in [0.12 + 0.07 * Double(i % 4), 0.42 + 0.1 * Double((i + 2) % 4)] {
        let p = onFloor(x, v), q = onFloor(x + 70, v)
        out.append(KoaBedroom.line("M\(p.0) \(p.1)H\(q.0)", c.plank, width: 1, opacity: 0.34))
      }
    }
    // ánh cửa sổ đổ xuống sàn, chia theo song cửa
    for (x0, x1) in [(214.0, 256.0), (266, 308), (318, 360)] {
      out.append(KoaBedroom.path("M\(x0 - 6) 362H\(x1 - 6)L\(x1 - 74) 560H\(x0 - 98)Z", "url(#tallBeam)"))
    }
    // tối dần ở chân tường: tường và sàn tách nhau; đồ có bóng đổ nên đứng hẳn trên sàn
    let shade = o.light ? 0.2 : 0.34
    out += [
      KoaBedroom.rect(left, 358, wide, 5, c.rail), KoaBedroom.rect(left, 363, wide, 30, "url(#tallFoot)"),
      KoaBedroom.ellipse(74, 398, 82, 11, "#000000", opacity: shade), KoaBedroom.ellipse(314, 402, 34, 8, "#000000", opacity: shade),
      KoaBedroom.ellipse(354, 405, 40, 9, "#000000", opacity: shade),
      // thảm tròn: bóng, thân, hai đường viền dệt
      KoaBedroom.ellipse(195, 449, 200, 65, "#000000", opacity: shade * 0.7), KoaBedroom.ellipse(195, 445, 198, 63, c.rug),
      ring(195, 445, 188, 59, c.trim, 2.4, 0.75), ring(195, 445, 178, 55, c.trim, 1, 0.45),
      KoaBedroom.ellipse(195, 440, 240, 104, "url(#tallPool)"),
    ]
    return out
  }

  private static func ring(_ x: Double, _ y: Double, _ rx: Double, _ ry: Double, _ colour: String, _ width: Double, _ opacity: Double) -> Element {
    Element(
      "Ellipse",
      [
        "cx": .number(x), "cy": .number(y), "rx": .number(rx), "ry": .number(ry), "fill": .string("none"), "stroke": .string(colour),
        "strokeWidth": .number(width), "opacity": .number(opacity),
      ])
  }

  /// Hai tường bên hội tụ về tường sau: phòng là một cái hộp thật, không phải một mặt phẳng. Phòng rộng ra thì hai góc
  /// lùi ra theo.
  static func sides(_ o: StudioScene.Options, reach: Double = 0) -> [Element] {
    let wall = StudioScene.skin(o).wall.1, k = o.light ? 0.5 : 0.7
    let (a, b, c, d) = (-90 - reach, 8 - reach, 382 + reach, 480 + reach)
    func face(_ p: String, _ dark: Double) -> [Element] {
      [KoaBedroom.path(p, wall, opacity: k), KoaBedroom.path(p, "#000000", opacity: dark)]
    }
    let dark = o.light ? 0.1 : 0.42
    return face("M\(a) -420L\(b) -170V362L\(a) 640Z", dark) + face("M\(d) -420L\(c) -170V362L\(d) 640Z", dark)
      + face("M\(a) -420L\(b) -170H\(c)L\(d) -420Z", dark * 0.7)
  }

  /// Điểm treo đèn trên trần (dây đèn x 195 từ y −360).
  public static let lampPivot = (x: 195.0, y: -360.0)

  /// Đèn trần đứng yên; chỉ lắc khi người dùng chạm vào đèn hay nghiêng máy mạnh (Kiệt 23/11 — trước đây tự lắc
  /// theo "gió" mỗi 26 giây). Mỗi cú đẩy là một dao động con lắc (nhịp 3,1 giây) tắt dần; nhiều cú đẩy CỘNG vào
  /// nhau nên đang lắc mà bị đẩy tiếp thì không giật. Chao và chùm sáng lắc theo; bụi trong chùm thì không.
  public struct LampSwing: Sendable {
    public static let period = 3.1
    /// Biên độ giảm còn 1/e sau chừng ấy giây.
    public static let decay = 2.4
    /// Biên độ của cú đẩy mạnh nhất (độ).
    public static let maxDegrees = 2.6
    /// Sau chừng ấy giây coi như đã yên.
    public static let life = 11.0
    private var pushes: [(at: Double, amp: Double)] = []

    public init() {}

    public var isEmpty: Bool { pushes.isEmpty }

    /// `strength` 0…1; `direction` ±1: dấu của góc đầu tiên. Góc dương = xoay chiều kim đồng hồ quanh điểm treo,
    /// tức chao lệch sang TRÁI trước; −1 thì chao lệch sang phải trước.
    public mutating func push(at t: Double, strength: Double, direction: Double = 1) {
      let a = max(0, min(1, strength)) * Self.maxDegrees * (direction < 0 ? -1 : 1)
      guard a != 0 else { return }
      pushes = pushes.filter { t - $0.at < Self.life }
      if pushes.count >= 4 { pushes.removeFirst() }
      pushes.append((t, a))
    }

    /// Góc lúc `t` (độ). 0 khi chưa ai đẩy hay đã yên.
    public func angle(at t: Double) -> Double {
      var sum = 0.0
      for p in pushes {
        let d = t - p.at
        guard d >= 0, d < Self.life else { continue }
        sum += p.amp * exp(-d / Self.decay) * sin(2 * Double.pi * d / Self.period)
      }
      return max(-Self.maxDegrees * 1.5, min(Self.maxDegrees * 1.5, sum))
    }

    /// Đang lắc (cần vẽ lại theo khung).
    public func moving(at t: Double) -> Bool { pushes.contains { t - $0.at < Self.life } }
  }

  /// Chùm sáng tách lớp riêng để app làm nhoè mép (`coneBlur`), chao đèn phía trên vẫn nét.
  public static let coneBlur = 10.0

  static func cone(_ o: StudioScene.Options, _ c: Ink) -> [Element] {
    guard o.lamp, o.decor["lamp"] == nil else { return [] }
    return [
      Element(
        "Defs",
        kids: [
          Element(
            "LinearGradient", ["id": .string("tallCone"), "x1": .number(0), "y1": .number(0), "x2": .number(0), "y2": .number(1)],
            kids: [
              Element("Stop", ["offset": .number(0), "stopColor": .string(c.cone), "stopOpacity": .number(0.55)]),
              Element("Stop", ["offset": .number(1), "stopColor": .string(c.cone), "stopOpacity": .number(0)]),
            ])
        ]),
      KoaBedroom.path("M158 -54L58 430H332L232 -54Z", "url(#tallCone)"),
    ]
  }

  /// Chỗ treo đèn đã mua: hình món phóng `boughtLampScale` quanh dây (x 195), móc treo (y 40 của hình) ở y −110.
  static let boughtLampScale = 1.25

  /// Hình đèn đã mua đặt lại theo phòng khung dọc (#799-B). Bỏ luồng sáng hình nón và hạt bụi của tranh phòng cũ
  /// (phòng khung dọc có luồng sáng / hạt bụi riêng ở lớp `cone`); giữ quầng, khung, bóng đèn, pha lê.
  static func boughtLamp(_ o: StudioScene.Options) -> [Element]? {
    guard let id = o.decor["lamp"], let v = StudioScene.decorData.variants["lamp.\(id)"] else { return nil }
    let skin = StudioScene.skin(o)
    let parts = v.filter { n in
      let t = n["t"]?.stringValue ?? "", fill = n["p"]?["fill"]?.stringValue ?? ""
      if t == "Path", fill.hasPrefix("url(#"), fill.contains("Cone") { return false }
      if t == "Circle", (n["p"]?["opacity"]?.doubleValue ?? 1) < 0.2, (n["p"]?["cy"]?.doubleValue ?? 0) > 90 { return false }
      if t == "Ellipse", fill == "url(#nsHalo)" { return false }
      return true
    }.compactMap { StudioScene.element($0, o, skin) }
    let s = boughtLampScale
    return [Element("G", matrix: [s, 0, 0, s, 195 - 195 * s, -110 - 40 * s], kids: parts)]
  }

  static func lamp(_ o: StudioScene.Options, _ c: Ink) -> [Element] {
    var out: [Element] = [Element("Defs", kids: [KoaBedroom.glow("tallHalo", c.glow, 0.6)])]
    guard o.decor["lamp"] == nil else {
      // Đèn đã mua (#799-B): hình của món phóng 1,25 (vừa bề ngang chao đèn), treo đúng chỗ chao đèn của phòng
      // khung dọc. Ban ngày không treo đèn (như đèn gốc, 15/10).
      guard o.lamp else { return [] }
      if let parts = boughtLamp(o) {
        out.append(KoaBedroom.ellipse(195, -36, 120, 90, "url(#tallHalo)"))
        return out + [KoaBedroom.line("M195 -360V-106", c.frame, width: 3)] + parts
      }
      return out + [KoaBedroom.line("M195 -360V30", c.frame, width: 3)]
    }
    // ban ngày đèn tắt (quyết định 15/10): vẫn có chao đèn, không có chùm sáng
    if o.lamp { out.append(KoaBedroom.ellipse(195, -36, 120, 90, "url(#tallHalo)")) }
    let dome = "M143 -56C147 -92 170 -110 195 -110C220 -110 243 -92 247 -56Z"
    out += [
      Element("Defs", kids: [KoaBedroom.linear("tallShade", [(0, c.shade.1), (0.45, c.shade.0), (1, c.shade.1)], horizontal: true)]),
      KoaBedroom.line("M195 -360V-116", c.frame, width: 2.6), KoaBedroom.rect(188, -122, 14, 14, c.frame, r: 3),
      KoaBedroom.path(dome, "url(#tallShade)"),
      KoaBedroom.path("M158 -62C161 -84 172 -98 184 -103C176 -92 170 -78 169 -62Z", "#FFFFFF", opacity: 0.28),
      KoaBedroom.ellipse(195, -56, 52, 8.5, c.shade.1), KoaBedroom.ellipse(195, -55.4, 47, 6.6, o.lamp ? c.cone : c.frame),
    ]
    if o.lamp { out.append(KoaBedroom.ellipse(195, -53, 15, 9, "#FFFFFF", opacity: 0.95)) }
    // tơ rối quấn dây đèn: cùng tầng với đèn nên trôi theo dây khi máy quay lia
    return out + dust(o, layer: "lamp", skin: StudioScene.skin(o))
  }
}
