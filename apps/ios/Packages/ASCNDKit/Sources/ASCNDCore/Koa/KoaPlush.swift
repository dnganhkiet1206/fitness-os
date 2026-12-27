import Foundation

/// Volume for Koa in the language of the room: soft light from the lamp above, soft shade under and behind, and the faint light a
/// velvet surface catches at its edge. No fur is drawn and the outline does not change.
///
/// The coat is chosen by the kind of part, not by one drawing, so every build rank gets it. Its colours come from the light of the
/// place (`KoaAmbience`).
///
/// Koa có khối (Kiệt 24/12/2026: "nhìn phẳng lì k có độ khối và texture"; "phải phù hợp với bối cảnh app và phòng"). Không vẽ lông:
/// lông sợi bị loại 24/12, mép lông uốn bị loại 26/12 ("lông gì mà kì cục vậy"). Mềm nhờ ánh sáng. Kiệt duyệt 26/12/2026.
enum KoaPlush {
  typealias Element = KoaRender.Element
  typealias Value = KoaScene.Value
  typealias Stops = [(Double, Double)]

  /// Ánh sáng của nơi Koa đứng (`KoaAmbience`).
  typealias Tone = KoaAmbience.Tone

  /// Bề mặt nhung: mép khối bắt một vầng sáng mềm thay vì tối hẳn như nhựa.
  private static let nap: Stops = [(0, 0), (0.78, 0), (0.93, 0.16), (1, 0.3)]

  private static let fixed: Set<String> = [
    "head_front", "ear_left", "ear_right", "ear_left_inner", "ear_right_inner", "belly", "nose", "leg_left_lower", "leg_right_lower",
  ]

  /// Mảnh này là phần nào của Koa; `nil` là đồ mặc, mắt miệng… không đụng tới.
  static func kind(_ l: KoaLight.Lit, inArms: Bool, posed: Bool) -> String? {
    if let id = l.node.id, fixed.contains(id) { return id }
    guard case .string(let f)? = l.node.a?["fill"] else { return nil }
    if l.node.t == "ellipse", f.uppercased() == "#F3B5B5" { return "blush" }
    guard f.uppercased() == KoaLight.furHex else { return nil }
    if case .string(let d)? = l.node.a?["d"] {
      if d.hasPrefix("M66 268") { return "lap" }
    }
    if l.glow != nil { return "crown" }
    if posed { return l.node.t == "circle" ? "paw" : nil }
    if inArms { return l.node.id == "arm_left_upper" || l.node.id == "arm_right_upper" ? l.node.id : nil }
    return "body"
  }

  /// Các lượt vẽ phủ lên mảnh.
  static func coat(_ id: String, shape: String, props: [String: Value], tone: Tone) -> [Element] {
    let shade = tone.shade, lamp = tone.lamp
    func over(_ paint: Element) -> [Element] {
      var p = props
      p["fill"] = .string("url(#\(name(paint)))"); p["stroke"] = .string("none")
      return [Element("Defs", kids: [paint]), Element(shape, p)]
    }
    func ball(_ n: String, _ x: Double, _ y: Double, _ r: Double, _ c: String, _ s: Stops) -> [Element] { over(radial("plush-\(id)-\(n)", x, y, r, c, s)) }
    func slope(_ n: String, _ a: (Double, Double), _ b: (Double, Double), _ c: String, _ s: Stops) -> [Element] { over(linear("plush-\(id)-\(n)", a, b, c, s)) }
    var wash: [Element] = []
    if let w = tone.wash, id != "nose", id != "blush" {
      var p = props
      p["fill"] = .string(w); p["fillOpacity"] = .number(tone.washed); p["stroke"] = .string("none")
      wash = [Element(shape, p)]
    }
    let top: Stops = [(0, 0.55), (0.5, 0.26), (1, 0)]
    switch id {
    case "head_front":
      return wash + ball("form", 120, 84, 98, shade, [(0, 0), (0.6, 0), (0.84, 0.13), (1, 0.27)]) + slope("chin", (120, 138), (120, 169), shade, [(0, 0), (0.5, 0.06), (1, 0.22)])
        + ball("top", 120, 44, 56, lamp, top) + ball("nap", 120, 92, 92, lamp, Self.nap)
    case "crown": return wash + ball("top", 120, 44, 56, lamp, top)
    case "ear_left", "ear_right":
      let s = id == "ear_left" ? 1.0 : -1.0
      return wash + ball("tuck", 120, 96, 94, shade, [(0, 0.4), (0.62, 0.36), (0.86, 0.12), (1, 0)]) + slope("low", (120, 62), (120, 106), shade, [(0, 0), (1, 0.24)])
        + ball("top", 120 - s * 66, 20, 36, lamp, top)
    case "ear_left_inner", "ear_right_inner":
      let s = id == "ear_left_inner" ? 1.0 : -1.0
      return wash + ball("well", 120 - s * 60, 62, 34, "#EFA9A4", [(0, 0.46), (0.6, 0.26), (1, 0.04)]) + slope("lip", (120, 27), (120, 50), shade, [(0, 0.26), (0.5, 0.08), (1, 0)])
    case "body":
      let sides = [("sideL", 60.0), ("sideR", 180)].flatMap { ball($0.0, $0.1, 244, 50, shade, [(0, 0.3), (0.5, 0.18), (1, 0)]) }
      return wash + slope("neck", (120, 158), (120, 188), shade, [(0, 0.3), (0.4, 0.16), (1, 0)]) + sides + slope("low", (120, 246), (120, 281), shade, [(0, 0), (1, 0.26)])
    case "belly":
      return wash + ball("round", 120, 210, 48, lamp, [(0, 0.5), (0.55, 0.22), (1, 0)]) + slope("low", (120, 238), (120, 272), shade, [(0, 0), (1, 0.18)])
    case "arm_left_upper", "arm_right_upper":
      let s = id == "arm_left_upper" ? 1.0 : -1.0
      func x(_ v: Double) -> Double { 120 + s * (v - 120) }
      return wash + slope("in", (x(90), 218), (x(60), 200), shade, [(0, 0.38), (0.5, 0.14), (1, 0)]) + ball("out", x(48), 208, 24, lamp, [(0, 0.4), (0.5, 0.18), (1, 0)])
        + slope("low", (x(60), 220), (x(52), 246), shade, [(0, 0), (1, 0.28)])
    case "leg_left_lower", "leg_right_lower":
      return wash + slope("under", (120, 256), (120, 278), shade, [(0, 0.42), (0.5, 0.18), (1, 0)]) + ball("toe", id == "leg_left_lower" ? 95 : 145, 276, 20, lamp, [(0, 0.42), (0.5, 0.2), (1, 0)])
        + slope("sole", (120, 280), (120, 295), shade, [(0, 0), (1, 0.34)])
    case "lap":
      let knees = [("kneeL", 88.0), ("kneeR", 152)].flatMap { ball($0.0, $0.1, 276, 26, lamp, [(0, 0.42), (0.5, 0.2), (1, 0)]) }
      return wash + slope("under", (120, 256), (120, 276), shade, [(0, 0.4), (0.6, 0.16), (1, 0)]) + knees + slope("sole", (120, 280), (120, 294), shade, [(0, 0), (1, 0.34)])
    case "paw":
      guard case .number(let x)? = props["cx"], case .number(let y)? = props["cy"] else { return [] }
      return wash + ball("top\(Int(x))", x, y - 4, 13, lamp, [(0, 0.42), (0.5, 0.2), (1, 0)]) + slope("low\(Int(x))", (x, y), (x, y + 14), shade, [(0, 0), (1, 0.28)])
    case "nose":
      return ball("round", 116, 95, 20, lamp, [(0, 0.2), (0.5, 0.08), (1, 0)]) + slope("low", (120, 106), (120, 127), "#10151F", [(0, 0), (1, 0.3)])
    default: return []
    }
  }

  // MARK: - Tay, má, bóng đầu

  /// Volume on an arm that bends: narrow ribbons inside each other, lighter towards the lamp, and a shade along the lower part.
  ///
  /// Khối cho tay cong: vài dải hẹp dần lồng nhau, sáng về phía đèn. `cloth` thì nhẹ hơn, để vải giữ nét vẽ của nó.
  static func limb(_ arm: KoaArm, from: Double, to: Double, thick: Double, mirrored: Bool, tone: Tone) -> [Element] {
    var out: [Element] = []
    func add(_ d: String, _ c: String, _ o: Double, lift: Double = 0) {
      out.append(Element("Path", ["d": .string(d), "fill": .string(c), "fillOpacity": .number(o)], matrix: lift == 0 ? nil : [1, 0, 0, 1, 0, -lift]))
    }
    for i in 1...6 {
      let k = Double(i)
      add(arm.ribbon(from + 0.06 + 0.02 * k, to, thick: thick * (1 - 0.13 * k), mirrored: mirrored, roundStart: true), tone.lamp, 0.085, lift: 0.55 * k)
    }
    return out
  }

  /// The plain colour under an arm that bends: the fur in soft shade, the same for the shoulder and the arm, so no joint shows.
  ///
  /// Màu nền của tay cong: lông trong bóng nhẹ, vai và tay cùng một màu nên không lộ chỗ nối.
  static func limbFur(flat: Bool, _ tone: Tone) -> String {
    mix(warmed(flat ? KoaLight.furHex : KoaLight.paint(KoaLight.furHex, 190), tone), tone.shade, 0.15)
  }

  /// Màu lông sau lớp phủ của nơi đứng, cho những mảnh tô một màu.
  static func warmed(_ hex: String, _ tone: Tone) -> String { tone.wash.map { mix(hex, $0, tone.washed) } ?? hex }

  private static func mix(_ a: String, _ b: String, _ k: Double) -> String {
    let x = KoaLight.channels(a), y = KoaLight.channels(b)
    return "#" + (0..<3).map { KoaLight.hex2((Double(x[$0]) * (1 - k) + Double(y[$0]) * k).rounded()) }.joined()
  }

  /// Volume on the arms of the sitting and holding poses, which the drawing makes from one thick line.
  static func line(_ props: [String: Value], tone: Tone) -> [Element] {
    func pass(_ c: String, _ width: Double, _ o: Double) -> Element {
      var p = props
      p["stroke"] = .string(c); p["strokeWidth"] = .number(width); p["strokeOpacity"] = .number(o)
      return Element("Path", p)
    }
    return (tone.wash.map { [pass($0, 26, tone.washed)] } ?? []) + [pass(tone.shade, 26, 0.13)] + (1...5).map { pass(tone.lamp, 26 - 4 * Double($0), 0.075) }
  }

  /// Má hồng tan vào lông thay cho hai hình tròn dán lên.
  static func blush(_ props: [String: Value]) -> [Element] {
    guard case .number(let rx)? = props["rx"], case .number(let ry)? = props["ry"] else { return [] }
    let paint = Element("RadialGradient", ["id": .string("plush-blush")], kids: [(0, 0.95), (0.45, 0.7), (1, 0)].map { KoaRender.stop($0.0, "#F2A3A3", $0.1) })
    var p = props
    p["rx"] = .number(rx * 1.5); p["ry"] = .number(ry * 1.55); p["fill"] = .string("url(#plush-blush)")
    return [Element("Defs", kids: [paint]), Element("Ellipse", p)]
  }

  /// Bóng của đầu đổ xuống cổ, vai và áo; vẽ ngay dưới đầu nên nghiêng theo đầu.
  static func chinShadow(_ tone: Tone) -> [Element] {
    let paint = Element("RadialGradient", ["id": .string("plush-chin")], kids: [(0, 0.42), (0.55, 0.3), (0.8, 0.1), (1, 0)].map { KoaRender.stop($0.0, tone.shade, $0.1) })
    return [
      Element("Defs", kids: [paint]),
      Element("Ellipse", ["cx": .number(120), "cy": .number(174), "rx": .number(44), "ry": .number(17), "fill": .string("url(#plush-chin)")]),
    ]
  }

  // MARK: - Dải màu

  private static func name(_ e: Element) -> String { if case .string(let s)? = e.props["id"] { return s }; return "" }

  private static func radial(_ id: String, _ x: Double, _ y: Double, _ r: Double, _ c: String, _ s: Stops) -> Element {
    Element("RadialGradient", ["id": .string(id), "gradientUnits": .string("userSpaceOnUse"), "cx": .number(x), "cy": .number(y), "r": .number(r)], kids: s.map { KoaRender.stop($0.0, c, $0.1) })
  }

  private static func linear(_ id: String, _ a: (Double, Double), _ b: (Double, Double), _ c: String, _ s: Stops) -> Element {
    Element(
      "LinearGradient", ["id": .string(id), "gradientUnits": .string("userSpaceOnUse"), "x1": .number(a.0), "y1": .number(a.1), "x2": .number(b.0), "y2": .number(b.1)],
      kids: s.map { KoaRender.stop($0.0, c, $0.1) })
  }
}
