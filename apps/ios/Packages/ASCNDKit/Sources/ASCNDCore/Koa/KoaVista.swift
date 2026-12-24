import Foundation

/// What Koa sees through the glass wall of the bedroom: a mountain with a flag on its summit, a lake, the night sky.
///
/// Cảnh sau vách kính phòng ngủ (24/12, Kiệt: phòng ngủ "chưa đủ ấn tượng"). Đỉnh núi cắm cờ và lối đèn lên đỉnh là chuyện
/// của app: mỗi ngày leo thêm một đoạn, ngủ dậy lại leo. Đêm có trăng đúng pha và cực quang; ngày có nắng, mây, chim.
///
/// Cùng toạ độ với `KoaBedroom`. Chia ba phần theo thứ tự vẽ: `stars` + nền trời (tĩnh, trong `KoaBedroom.tall`) → `sky`
/// (động) → `mountains` (tĩnh, trong `KoaBedroom.back`), nên cực quang luôn nằm sau núi.
public enum KoaVista {
  typealias Element = KoaRender.Element

  /// Nóc và mép dưới của khoảng kính.
  static let top = -135.0
  static let sill = 297.0
  /// Phần trời động cao hơn tranh bao nhiêu (lớp `sky` phải kéo lên ngần ấy).
  public static let rise = 130.0

  struct Palette {
    var sky: [(Double, String)]
    var far, farSnow, lit, shade, snow, snowShade, haze, lakeTop, lakeBottom, hill, shore, pine, trail: String
    var hazeAlpha: Double
  }

  static let night = Palette(
    sky: [(0, "#0A1030"), (0.42, "#17245A"), (0.7, "#34407F"), (0.86, "#6A5F9C"), (1, "#8A6E9E")],
    far: "#3C4683", farSnow: "#8C97D0", lit: "#38457F", shade: "#222C5C", snow: "#DCE4FF", snowShade: "#8391CC", haze: "#8F86C4",
    lakeTop: "#4D5794", lakeBottom: "#1B2553", hill: "#1A2550", shore: "#121A3C", pine: "#0D1430", trail: "#FFD08A", hazeAlpha: 0.5)

  static let day = Palette(
    sky: [(0, "#4F93D2"), (0.42, "#86BBE4"), (0.7, "#BBDCEF"), (0.88, "#F6E3C4"), (1, "#F9D9AE")],
    far: "#A3B9D9", farSnow: "#F2F7FF", lit: "#7F99BE", shade: "#5E79A3", snow: "#FFFFFF", snowShade: "#CFDDF2", haze: "#FFF1DA",
    lakeTop: "#A9D2E4", lakeBottom: "#5FA0C0", hill: "#7FA886", shore: "#5C8C6C", pine: "#3F7058", trail: "#FFFFFF", hazeAlpha: 0.7)

  /// Đỉnh núi.
  static let summit = (x: 264.0, y: 60.0)

  static func skyGradient(light: Bool) -> Element { KoaBedroom.linear("vistaSky", (light ? day : night).sky) }

  static func gradients(light: Bool) -> [Element] {
    let p = light ? day : night
    func fade(_ id: String, _ colour: String, _ alpha: Double) -> Element {
      Element(
        "LinearGradient", ["id": .string(id), "x1": .number(0), "y1": .number(0), "x2": .number(0), "y2": .number(1)],
        kids: [(0.0, 0.0), (0.75, alpha), (1, alpha)].map {
          Element("Stop", ["offset": .number($0.0), "stopColor": .string(colour), "stopOpacity": .number($0.1)])
        })
    }
    return [
      fade("vistaHaze", p.haze, p.hazeAlpha), KoaBedroom.linear("vistaLake", [(0, p.lakeTop), (1, p.lakeBottom)]),
      KoaBedroom.linear("vistaLit", [(0, p.lit), (1, p.far)]), KoaBedroom.linear("vistaShade", [(0, p.shade), (1, p.lit)]),
      KoaBedroom.glow("vistaCabin", "#FFC36B", light ? 0.2 : 0.7),
    ]
  }

  /// Sao tĩnh và dải ngân hà mờ. Ban ngày không có gì.
  static func stars(light: Bool, left: Double, right: Double) -> [Element] {
    guard !light else { return [] }
    var out: [Element] = []
    var seed: UInt64 = 24
    func next() -> Double {
      seed = seed &* 6_364_136_223_846_793_005 &+ 1_442_695_040_888_963_407
      return Double(seed >> 33) / Double(1 << 31)
    }
    let count = Int((right - left) / 510 * 110)
    for _ in 0..<count {
      let x = left + 4 + next() * (right - left - 8), y = top + 6 + pow(next(), 1.35) * 300, r = 0.35 + 0.65 * pow(next(), 3)
      out.append(KoaBedroom.ellipse(x, y, r, r, "#FFFFFF", opacity: 0.35 + 0.5 * next()))
    }
    // dải ngân hà: bụi sao dày theo một đường chéo
    for _ in 0..<70 {
      let u = next(), spread = (next() + next() - 1) * 26
      out.append(KoaBedroom.ellipse(36 + 190 * u + spread * 0.7, 150 - 250 * u + spread, 0.45, 0.45, "#D9DEFF", opacity: 0.2 + 0.35 * next()))
    }
    return out
  }

  /// The sky part of the glass wall, as a polygon in scene coordinates.
  public static func glass(reach: Double = 0) -> [(x: Double, y: Double)] {
    let left = -KoaBedroom.brim(reach), right = 390 + KoaBedroom.brim(reach), eave = -121 + (195 - left) * 280 / 255, foot = max(eave, 236)
    return [(195, -121), (right, eave), (right, foot), (left, foot), (left, eave)]
  }

  /// Northern lights, night only. The app draws this layer blurred and clipped to `glass`, under `sky`.
  public static func aurora(t: Double, light: Bool, reach: Double = 0) -> [KoaRender.Element] {
    guard !light else { return [] }
    let left = -KoaBedroom.brim(reach), right = 390 + KoaBedroom.brim(reach)
    return ribbons.indices.flatMap { ribbon($0, t, left: left, right: right) }
  }

  /// The moving sky: moon in its real phase, aurora and twinkling stars at night; sun, clouds and a bird by day.
  /// Clipped to the glass, drawn over the still sky and under the mountains.
  public static func sky(t: Double, light: Bool, moon: Double = 0.18, reach: Double = 0) -> [KoaRender.Element] {
    let left = -KoaBedroom.brim(reach), right = 390 + KoaBedroom.brim(reach)
    let glass = "M" + glass(reach: reach).map { "\($0.x) \($0.y)" }.joined(separator: "L") + "Z"
    var kids: [Element] = []
    var defs: [Element] = [Element("ClipPath", ["id": .string("vistaGlass")], kids: [KoaBedroom.path(glass, "#000000")])]
    if light {
      defs.append(KoaBedroom.glow("vistaSun", "#FFF3CF", 0.95))
      kids += [KoaBedroom.ellipse(124, 104, 84, 84, "url(#vistaSun)"), KoaBedroom.ellipse(124, 104, 17, 17, "#FFF8E2")]
      for (speed, y, r, a) in [(3.4, 58.0, 1.3, 0.9), (2.1, 152.0, 1.0, 0.75), (2.7, -46.0, 0.9, 0.7)] {
        let x = left - 90 + (t * speed + y * 3 + 400).truncatingRemainder(dividingBy: right - left + 120)
        kids.append(
          KoaBedroom.path(
            "M\(x) \(y)q\(4 * r) \(-13 * r) \(18 * r) \(-9 * r)q\(9 * r) \(-15 * r) \(25 * r) \(-3 * r)q\(15 * r) \(-5 * r) \(17 * r) \(12 * r)Z", "#FFFFFF", opacity: a))
      }
    } else {
      defs.append(KoaBedroom.glow("vistaMoon", "#F2E3B3", 0.4))
      for (i, s) in [(82.0, 60.0, 1.3), (150, 24, 1.1), (226, 34, 1.4), (300, 52, 1.1), (174, -58, 1.3), (214, -84, 1.0), (40, 122, 1.0), (346, 104, 1.2)].enumerated() {
        let a = 0.55 + 0.45 * sin(t * (1.1 + Double(i) * 0.31) + Double(i) * 1.7), r = s.2
        kids.append(KoaBedroom.path("M\(s.0) \(s.1 - r * 3)L\(s.0 + r * 0.6) \(s.1 - r * 0.6)L\(s.0 + r * 3) \(s.1)L\(s.0 + r * 0.6) \(s.1 + r * 0.6)L\(s.0) \(s.1 + r * 3)L\(s.0 - r * 0.6) \(s.1 + r * 0.6)L\(s.0 - r * 3) \(s.1)L\(s.0 - r * 0.6) \(s.1 - r * 0.6)Z", "#FFFFFF", opacity: 0.85 * a))
      }
      kids += [
        KoaBedroom.ellipse(124, 104, 58, 58, "url(#vistaMoon)"), KoaBedroom.ellipse(124, 104, 18, 18, "#F2E3B3", opacity: 0.14),
        KoaBedroom.path(StudioScene.moonPath(cx: 124, cy: 104, r: 18, phase: moon), "#F6EACB"),
      ]
    }
    kids += KoaBedroom.flyby(light ? KoaBedroom.day : KoaBedroom.night, t)
    return [Element("Defs", kids: defs), Element("G", ["clipPath": .string("url(#vistaGlass)")], kids: kids)]
  }

  /// Ba dải cực quang: màu chân, màu ngọn, độ sáng, độ cao chân, bề cao, nhịp.
  private static let ribbons: [(low: String, high: String, alpha: Double, base: Double, tall: Double, pace: Double)] = [
    ("#58E6B0", "#7C6BE8", 0.2, 88, 120, 0.16), ("#7DF0CB", "#4FB8E0", 0.16, 14, 96, 0.22), ("#62DDBF", "#A978EA", 0.1, 146, 74, 0.13),
  ]

  /// Một dải lụa sáng. Xếp vài lớp mỏng cùng lượn theo mép dưới: chân sáng nhất, tan dần lên trên; app làm nhoè cả
  /// lớp nên không thấy bậc.
  private static func ribbon(_ i: Int, _ t: Double, left: Double, right: Double) -> [Element] {
    let a = ribbons[i], n = Double(i)
    let xs = Array(stride(from: left - 20, through: right + 20, by: 15))
    let low = xs.map { x -> Double in
      let wave = 22 * sin(x * 0.017 + t * a.pace + n * 2.1) + 7 * sin(x * 0.045 - t * a.pace * 1.7 + n)
      return a.base + wave - 0.16 * (x - 195)
    }
    // bề cao thay đổi dọc theo dải nên trông như rèm có nếp
    let tall = xs.map { x -> Double in a.tall * (0.62 + 0.24 * sin(x * 0.05 + t * a.pace * 2.3 + n) + 0.14 * sin(x * 0.13 - t * a.pace * 3 + n)) }
    let pulse = 0.82 + 0.18 * sin(t * 0.4 + n * 1.9)
    return [(0, 0.14), (0, 0.3), (0, 0.5), (0, 0.74), (0, 1.0)].enumerated().map { j, band in
      let foot = xs.indices.map { "\(xs[$0]) \(low[$0] - a.tall * band.0)" }
      let head = xs.indices.reversed().map { "\(xs[$0]) \(low[$0] - tall[$0] * band.1)" }
      return KoaBedroom.path("M" + foot.joined(separator: "L") + "L" + head.joined(separator: "L") + "Z", j < 3 ? a.low : a.high, opacity: a.alpha * pulse)
    }
  }

  /// Dãy núi, hồ, bờ thông: hình đứng yên, chừa trống phần trời.
  static func mountains(light: Bool, left: Double, right: Double) -> [Element] {
    let p = light ? day : night, s = summit
    var out: [Element] = []
    // dãy xa, đi tiếp ra hai bên ở màn rộng
    for k in stride(from: -(((-left) / 390).rounded(.up)), through: ((right - 390) / 390).rounded(.up), by: 1) {
      let o = k * 390
      func pt(_ v: [(Double, Double)]) -> String { v.map { "\(min(right, max(left, $0.0 + o))) \($0.1)" }.joined(separator: "L") }
      out.append(KoaBedroom.path("M" + pt([(0, 240), (0, 176), (26, 158), (54, 128), (80, 156), (104, 172), (132, 150), (158, 172), (190, 190), (300, 176), (332, 140), (352, 122), (374, 150), (390, 176), (390, 240)]) + "Z", p.far))
      out.append(KoaBedroom.path("M" + pt([(54, 128), (38, 145), (46, 143), (53, 152), (60, 141), (68, 149), (70, 145)]) + "Z", p.farSnow, opacity: 0.8))
      out.append(KoaBedroom.path("M" + pt([(352, 122), (337, 135), (345, 135), (351, 145), (358, 136), (366, 144), (366, 140)]) + "Z", p.farSnow, opacity: 0.8))
    }
    // đỉnh chính: mặt sáng bên trái (phía trăng), mặt tối bên phải
    out += [
      KoaBedroom.path("M118 242L150 206L176 178L196 150L214 124L230 104L246 78L\(s.x) \(s.y)L278 82L292 94L306 120L324 138L342 164L362 186L390 214V242Z", "url(#vistaLit)"),
      KoaBedroom.path("M\(s.x) \(s.y)L269 84L262 104L275 126L266 152L281 180L272 212L284 242H390V214L362 186L342 164L324 138L306 120L292 94L278 82Z", "url(#vistaShade)"),
      // nếp đá ở mặt sáng
      KoaBedroom.path("M246 118L230 150L236 176L218 206L228 242H250L240 208L252 178L244 150Z", p.shade, opacity: 0.35),
      KoaBedroom.path("M204 150L190 184L198 206L180 242H198L212 208L204 184Z", p.shade, opacity: 0.28),
      // tuyết
      KoaBedroom.path("M\(s.x) \(s.y)L246 78L230 104L210 130L220 126L225 140L233 121L239 138L247 116L253 130L262 104L269 84Z", p.snow),
      KoaBedroom.path("M\(s.x) \(s.y)L278 82L292 94L307 122L298 117L294 132L285 113L280 130L275 126L262 104L269 84Z", p.snowShade),
      KoaBedroom.path("M214 142L204 160L213 156ZM252 144L246 164L256 158ZM292 146L300 164L288 158Z", p.snow, opacity: 0.55),
    ]
    // lối lên đỉnh: chấm đèn thưa dần, và lá cờ
    for (i, d) in [(222.0, 234.0), (232, 224), (226, 212), (238, 201), (247, 190), (240, 177), (250, 165), (258, 153), (250, 141), (257, 129), (264, 117), (258, 104), (265, 92), (262, 79)].enumerated() {
      let r = 1.5 - 0.055 * Double(i)
      if !light { out.append(KoaBedroom.ellipse(d.0, d.1, r * 2.6, r * 2.6, p.trail, opacity: 0.22)) }
      out.append(KoaBedroom.ellipse(d.0, d.1, r, r, p.trail, opacity: 0.95))
    }
    out += [
      KoaBedroom.line("M\(s.x) \(s.y + 2)V\(s.y - 17)", light ? "#5B4636" : "#F1E6D2", width: 1.5),
      KoaBedroom.path("M\(s.x + 0.6) \(s.y - 17)Q\(s.x + 7) \(s.y - 20) \(s.x + 15) \(s.y - 14)Q\(s.x + 8) \(s.y - 10) \(s.x + 0.6) \(s.y - 7.6)Z", "#E2643C"),
    ]
    // sương chân núi rồi mặt hồ
    let wide = right - left
    out += [
      KoaBedroom.rect(left, 176, wide, 66, "url(#vistaHaze)"), KoaBedroom.path("M\(left) 240V226Q60 214 130 230Q190 238 250 232Q330 220 \(right) 230V240Z", p.hill, opacity: 0.85),
      KoaBedroom.rect(left, 238, wide, 60, "url(#vistaLake)"),
      // bóng núi trên hồ
      KoaBedroom.path("M196 239L232 266L\(s.x) 288L300 262L340 239Z", p.shade, opacity: 0.4), KoaBedroom.path("M244 272L\(s.x) 288L282 274L272 270L262 277L254 269Z", p.snow, opacity: 0.35),
    ]
    for (x, y, w) in [(206.0, 246.0, 40.0), (258, 251, 62), (214, 259, 34), (286, 263, 44), (232, 272, 58), (300, 279, 30), (206, 284, 40)] {
      out.append(KoaBedroom.line("M\(x) \(y)H\(x + w)", "#FFFFFF", width: 0.9, opacity: light ? 0.4 : 0.16))
    }
    // nhà gỗ sáng đèn bên kia hồ
    out += [
      KoaBedroom.ellipse(217, 231, 17, 13, "url(#vistaCabin)"), KoaBedroom.path("M209 237V230L217 223L225 230V237Z", light ? "#8A5C3E" : "#2A1D22"),
      KoaBedroom.rect(214.4, 230, 5, 4.4, "#FFD48A"), KoaBedroom.path("M215 240H219L221 256H213Z", "#FFD48A", opacity: light ? 0.12 : 0.3),
    ]
    // bờ gần và hàng thông
    out.append(KoaBedroom.path("M\(right) 252Q356 254 338 268Q318 284 284 298H\(right)Z", p.shore))
    out.append(KoaBedroom.path("M\(left) 250Q150 250 192 272Q212 284 226 298H\(left)Z", p.shore))
    for (x, y, h) in [(318.0, 288.0, 34.0), (334, 278, 52), (352, 272, 74), (371, 270, 60), (386, 268, 84), (196, 284, 38), (208, 292, 26)] { out += pine(x, y, h, p) }
    for x in stride(from: 404.0, to: right - 12, by: 22) { out += pine(x, 268, 58 + 22 * sin(x), p) }
    for x in stride(from: -14.0, to: left + 12, by: -22) { out += pine(x, 262, 58 + 22 * sin(x), p) }
    return out
  }

  /// Cây thông bốn tầng.
  private static func pine(_ x: Double, _ y: Double, _ h: Double, _ p: Palette) -> [Element] {
    let w = h * 0.24
    var d = ""
    for (a, b, k) in [(1.0, 0.62, 0.5), (0.78, 0.4, 0.72), (0.56, 0.18, 0.88), (0.36, 0.0, 1.0)] {
      d += "M\(x) \(y - h * a)L\(x + w * k) \(y - h * b)Q\(x) \(y - h * b - h * 0.04) \(x - w * k) \(y - h * b)Z"
    }
    return [KoaBedroom.path(d, p.pine)]
  }
}
