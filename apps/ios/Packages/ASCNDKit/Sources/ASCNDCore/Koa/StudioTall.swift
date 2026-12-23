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

  struct Ink {
    var sky: [(Double, String)], moon, frame, sill, panel, rail, glow, cone, shade, floorTop, floorBottom, plank, rug: String
    var city, lit: String
    var stars: Bool
  }

  static func ink(_ o: StudioScene.Options) -> Ink {
    o.light
      ? Ink(
        sky: [(0, "#8EC5F0"), (0.6, "#BFDDF5"), (1, "#FFE2A8")], moon: "#FFF3CF", frame: "#CFA982", sill: "#B98D62",
        panel: "#E2CFB1", rail: "#C9A982", glow: "#FFE3A8", cone: "#FFF0C9", shade: "#B98D62", floorTop: "#D9B48C",
        floorBottom: "#B98D65", plank: "#5B3A20", rug: "#D98A6A", city: "#B9C7DC", lit: "#FFFFFF", stars: false)
      : Ink(
        sky: [(0, "#0D1140"), (0.65, "#2A2466"), (1, "#7A4E7E")], moon: "#D9D2FF", frame: "#3A3278", sill: "#4A3F8C",
        panel: "#2A2361", rail: "#4A3F8C", glow: "#FFB15C", cone: "#FFCF8A", shade: "#2E2670", floorTop: "#3A2A4F",
        floorBottom: "#191330", plank: "#FFFFFF", rug: "#6D3F8F", city: "#141447", lit: "#FFBF63", stars: true)
  }

  /// Cây phần tử của một lớp. `reach`: xem `Wide`.
  public static func tree(_ o: StudioScene.Options, layer id: String, reach: Double = 0) -> [KoaRender.Element] {
    let c = ink(o)
    switch id {
    case "sky": return boughtWindow(o) ?? sky(c, bays: Wide.bays(o, reach: reach))
    case "city": return o.decor["window"] != nil ? [] : city(c, bays: Wide.bays(o, reach: reach))
    case "wall": return wall(o, c, reach: reach)
    case "floor": return floor(c, reach: reach)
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
    let table = o.light ? StudioScene.lightSkins : StudioScene.skins
    let skin = table[o.skin] ?? table["default"]!
    var defs: [Element] = [], glass: Element?, inner: Element?
    for n in v {
      let t = n["t"]?.stringValue ?? ""
      if t == "Defs" { if let e = StudioScene.element(n, o, skin) { defs.append(e) } }
      if t == "Rect", (n["p"]?["fill"]?.stringValue ?? "").hasPrefix("url(#decor"), glass == nil { glass = StudioScene.element(n, o, skin) }
      // biển (thời tiết, Kiệt duyệt 23/11): vệt trăng và gợn sóng vẽ động theo phối cảnh (`StudioWeather`), bỏ bản
      // tĩnh của tranh — lọc trên dữ liệu gốc, TRƯỚC khi đổi màu ban ngày (Devin #1005)
      if t == "G", n["p"]?["clipPath"] != nil { inner = StudioScene.element(id == "ocean" ? Self.withoutSeaGlint(n) : n, o, skin) }
    }
    guard var glass, let inner else { return nil }
    glass.props["rx"] = .number(0)
    // ô kính gốc 278…361 × 101…206 → ô cửa vòm 206…368 × −151…160: trời giãn kín, cảnh giữ tỉ lệ, chạm bậu
    let sx = 162.0 / 83, sy = 311.0 / 105
    let u = 162.0 / 83
    return defs + [
      Element("G", matrix: [sx, 0, 0, sy, 206 - 278 * sx, -151 - 101 * sy], kids: [glass]),
      Element("G", matrix: [u, 0, 0, u, 206 - 278 * u, 160 - 206 * u], kids: [inner]),
    ]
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
    let table = o.light ? StudioScene.lightSkins : StudioScene.skins
    let skin = table[o.skin] ?? table["default"]!
    let left = -60 - reach, wide = 510 + 2 * reach, bays = [0] + Wide.bays(o, reach: reach)
    func hole(_ dx: Double) -> String { "M\(206 + dx) 160V-70A81 81 0 0 1 \(368 + dx) -70V160Z" }
    var solid = Element(
      "Path",
      [
        "d": .string("M\(left) -340H\(left + wide)V372H\(left)Z" + bays.map(hole).joined()), "fill": .string("url(#tallWall)"),
        "fillRule": .string("evenodd"),
      ])
    solid.kids = []
    var out: [Element] = [Element("Defs", kids: [KoaBedroom.linear("tallWall", [(0, skin.wall.0), (1, skin.wall.1)])]), solid]
    // cột tường ngăn các ô (chỉ có trên màn rộng): thân cột, mặt bên khuất sáng
    for x in Wide.columns(reach: reach) {
      out += [
        KoaBedroom.rect(x - 11, -340, 22, 640, c.frame, opacity: 0.5),
        KoaBedroom.rect(x + 5, -340, 6, 640, "#000000", opacity: 0.12),
      ]
    }
    for dx in bays {
      out += [
        KoaBedroom.line(hole(dx), c.frame, width: 9),
        KoaBedroom.line("M\(287 + dx) -151V160M\(206 + dx) -6H\(368 + dx)", c.frame, width: 5),
        KoaBedroom.rect(194 + dx, 160, 186, 12, c.sill, r: 4),
      ]
    }
    // chân tường ốp ván
    out += [KoaBedroom.rect(left, 300, wide, 62, c.panel, opacity: 0.6), KoaBedroom.rect(left, 298, wide, 5, c.rail)]
    for x in stride(from: -40.0 - (reach / 62).rounded(.up) * 62, to: 440 + reach, by: 62) {
      out.append(KoaBedroom.rect(x, 310, 50, 42, c.rail, r: 3, opacity: 0.16))
    }
    out += sign(o, skin, c)
    return out + dust(o, layer: "wall", skin: skin)
  }

  /// Bụi và tơ nhện trên tường cao theo mức bụi (cộng dồn), chỉ phần của một lớp.
  static func dust(_ o: StudioScene.Options, layer: String, skin: StudioScene.Skin) -> [Element] {
    guard o.dust > 0 else { return [] }
    return (1...min(3, o.dust)).flatMap { StudioScene.decorData.tallDust["\($0)"] ?? [] }
      .filter { $0["layer"]?.stringValue == layer }
      .compactMap { StudioScene.element($0, o, skin) }
  }

  /// Bảng hiệu vẽ lại: tấm neon treo hai dây, viền sáng đôi, chữ của tranh gốc theo ngôn ngữ app.
  static func sign(_ o: StudioScene.Options, _ skin: StudioScene.Skin, _ c: Ink) -> [Element] {
    let plate = o.light ? "#3A2C3F" : "#141238"
    let edge = o.light ? "#E8A23D" : "#8F83FF"
    // Tia sét + ba dòng chữ cao 138…200 (dấu nặng của "MẠNH" thò xuống): 1.4 và tâm 169.5 cho lề trên dưới bằng nhau.
    // Trước là 1.5 quanh 167, dòng cuối đè lên viền dưới (22/12).
    let s = 1.4
    return [
      KoaBedroom.line("M46 -360V\(sign.y)M134 -360V\(sign.y)", c.rail, width: 2.4),
      KoaBedroom.rect(sign.x - 2, sign.y + 5, sign.w + 4, sign.h, "#000000", r: 18, opacity: 0.28),
      KoaBedroom.rect(sign.x, sign.y, sign.w, sign.h, plate, r: 16),
      Element(
        "Rect",
        [
          "x": .number(sign.x + 5), "y": .number(sign.y + 5), "width": .number(sign.w - 10), "height": .number(sign.h - 10),
          "rx": .number(12), "fill": .string("none"), "stroke": .string(edge), "strokeWidth": .number(2.5),
        ]),
      Element("G", matrix: [s, 0, 0, s, sign.x + sign.w / 2 - 66 * s, sign.y + sign.h / 2 - 169.5 * s], kids: StudioScene.poster(o)),
    ]
  }

  /// Chỗ treo bảng: dưới nút quay lại, trên cây trên kệ.
  public static let sign = (x: 20.0, y: -60.0, w: 140.0, h: 112.0)

  static func floor(_ c: Ink, reach: Double = 0) -> [Element] {
    let left = -60 - reach, wide = 510 + 2 * reach
    var out: [Element] = [
      Element(
        "Defs",
        kids: [
          KoaBedroom.linear("tallFloor", [(0, c.floorTop), (1, c.floorBottom)]),
          KoaBedroom.glow("tallPool", c.cone, 0.5),
        ]),
      KoaBedroom.rect(left, 360, wide, 420, "url(#tallFloor)"),
      KoaBedroom.rect(left, 358, wide, 4, c.rail, opacity: 0.8),
    ]
    // ván hội tụ: màn rộng thì cần thêm ván hai bên cho kín hàng sát tường
    let planks = (reach / 0.34 / 70).rounded(.up) * 70
    for x in stride(from: -420.0 - planks, to: 820 + planks, by: 70) {
      let spread = (x - 195) * 0.34
      out.append(KoaBedroom.line("M\(195 + spread) 362L\(x) 780", c.plank, width: 1.4, opacity: 0.09))
    }
    // tối dần ở chân tường: tường và sàn tách nhau; đồ có bóng đổ nên đứng hẳn trên sàn
    out += [
      Element(
        "Defs",
        kids: [
          Element(
            "LinearGradient", ["id": .string("tallFoot"), "x1": .number(0), "y1": .number(0), "x2": .number(0), "y2": .number(1)],
            kids: [
              Element("Stop", ["offset": .number(0), "stopColor": .string("#000000"), "stopOpacity": .number(0.4)]),
              Element("Stop", ["offset": .number(1), "stopColor": .string("#000000"), "stopOpacity": .number(0)]),
            ])
        ]),
      KoaBedroom.rect(left, 362, wide, 30, "url(#tallFoot)"),
      KoaBedroom.ellipse(74, 398, 82, 11, "#000000", opacity: 0.32),
      KoaBedroom.ellipse(314, 402, 34, 8, "#000000", opacity: 0.32),
      KoaBedroom.ellipse(354, 405, 40, 9, "#000000", opacity: 0.32),
      KoaBedroom.ellipse(195, 444, 196, 62, c.rug, opacity: 0.5),
      KoaBedroom.ellipse(195, 440, 240, 104, "url(#tallPool)"),
    ]
    return out
  }

  /// Hai tường bên hội tụ về tường sau: phòng là một cái hộp thật, không phải một mặt phẳng. Phòng rộng ra thì hai góc
  /// lùi ra theo.
  static func sides(_ o: StudioScene.Options, reach: Double = 0) -> [Element] {
    let shade = o.light ? "#8A6A4C" : "#05061A"
    let (a, b, c, d) = (-90 - reach, 8 - reach, 382 + reach, 480 + reach)
    return [
      KoaBedroom.path("M\(a) -420L\(b) -170V362L\(a) 640Z", shade, opacity: o.light ? 0.3 : 0.62),
      KoaBedroom.path("M\(d) -420L\(c) -170V362L\(d) 640Z", shade, opacity: o.light ? 0.3 : 0.62),
      KoaBedroom.path("M\(a) -420L\(b) -170H\(c)L\(d) -420Z", shade, opacity: o.light ? 0.2 : 0.45),
    ]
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
    let table = o.light ? StudioScene.lightSkins : StudioScene.skins
    let skin = table[o.skin] ?? table["default"]!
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
        return out + [KoaBedroom.line("M195 -360V-106", c.rail, width: 3.5)] + parts
      }
      return out + [KoaBedroom.line("M195 -360V30", c.rail, width: 3.5)]
    }
    // ban ngày đèn tắt (quyết định 15/10): vẫn có chao đèn, không có chùm sáng
    if o.lamp {
      out.append(KoaBedroom.ellipse(195, -36, 120, 90, "url(#tallHalo)"))
    }
    out += [
      KoaBedroom.line("M195 -360V-106", c.rail, width: 3.5),
      KoaBedroom.path("M146 -56Q195 -136 244 -56Z", c.shade),
      KoaBedroom.ellipse(195, -55, 49, 9, o.lamp ? c.cone : c.panel),
    ]
    // tơ rối quấn dây đèn: cùng tầng với đèn nên trôi theo dây khi máy quay lia
    let table = o.light ? StudioScene.lightSkins : StudioScene.skins
    return out + dust(o, layer: "lamp", skin: table[o.skin] ?? table["default"]!)
  }
}
