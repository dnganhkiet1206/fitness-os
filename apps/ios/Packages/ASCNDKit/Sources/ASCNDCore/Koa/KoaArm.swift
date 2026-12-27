import Foundation

/// A drawn arm with a shoulder, an elbow and a hand, used whenever Koa raises or bends an arm.
///
/// The original art only has a hanging arm. Turning that one shape around the shoulder gave a short stub with the sleeve
/// sliced off (Kiệt 24/12: "dáng bị lỗi ở cánh tay"). Here the outline is computed from the three joints, and whatever Koa
/// wears on the arm (sleeve, cuff, wrap) follows the same line.
///
/// Toạ độ theo khung 240 × 300 của bản vẽ, tính cho tay BÊN TRÁI màn hình; tay phải là hình soi gương.
public struct KoaArm: Sendable, Hashable {
  public struct Point: Sendable, Hashable {
    public var x: Double, y: Double
    public init(_ x: Double, _ y: Double) { self.x = x; self.y = y }
  }

  public var elbow: Point
  public var hand: Point

  public init(elbow: Point, hand: Point) {
    self.elbow = elbow
    self.hand = hand
  }

  static let shoulder = Point(84, 180)
  /// Khuỷu bo bao xa về mỗi phía, so với khúc tay ngắn hơn.
  private static let bend = 0.3

  /// Khuỷu gập gắt bao nhiêu 0…1, liền mạch để gấu áo ngắn tay rút lên từ từ khi tay đang co.
  var tightness: Double {
    let ax = elbow.x - Self.shoulder.x, ay = elbow.y - Self.shoulder.y, bx = hand.x - elbow.x, by = hand.y - elbow.y
    let c = (ax * bx + ay * by) / max(0.001, hypot(ax, ay) * hypot(bx, by))
    return min(1, max(0, (0.2 - c) / 0.5))
  }

  /// `u` ngay sau khuỷu, nơi cẳng tay bắt đầu thẳng: lớp trên đầu cắt ở đây để vết cắt không nằm giữa chỗ gập.
  var forearmStart: Double {
    let l1 = hypot(elbow.x - Self.shoulder.x, elbow.y - Self.shoulder.y), l2 = max(0.001, hypot(hand.x - elbow.x, hand.y - elbow.y))
    return 0.5 + 0.5 * Self.bend * min(l1, l2) / l2
  }
  /// Tay buông, trùng tay của bản vẽ: các dáng hiện dần từ đây.
  static let rest = KoaArm(elbow: Point(62, 206), hand: Point(51, 230))
  static let hip = KoaArm(elbow: Point(50, 204), hand: Point(79, 221))

  /// Upper arm plus forearm. Koa's arms are short and chubby: a pose may stretch them a little, never into long limbs.
  ///
  /// Dài cả tay. Tay Koa ngắn và mập (tay buông dài 60): dáng nào phải kéo dài quá `longest` mới làm được thì bỏ dáng ấy.
  var length: Double { hypot(elbow.x - Self.shoulder.x, elbow.y - Self.shoulder.y) + hypot(hand.x - elbow.x, hand.y - elbow.y) }
  static let longest = 82.0

  func mixed(from a: KoaArm, _ k: Double) -> KoaArm {
    func m(_ p: Double, _ q: Double) -> Double { p + (q - p) * k }
    return KoaArm(
      elbow: Point(m(a.elbow.x, elbow.x), m(a.elbow.y, elbow.y)), hand: Point(m(a.hand.x, hand.x), m(a.hand.y, hand.y)))
  }

  /// Cẳng tay xoay quanh khuỷu.
  func swung(_ deg: Double) -> KoaArm {
    let r = deg * .pi / 180, dx = hand.x - elbow.x, dy = hand.y - elbow.y
    var out = self
    out.hand = Point(elbow.x + dx * cos(r) - dy * sin(r), elbow.y + dx * sin(r) + dy * cos(r))
    return out
  }

  /// Một điểm trên trục tay: vị trí, pháp tuyến, nửa bề rộng.
  struct Sample { let p: Point, n: Point, w: Double }

  /// Trục tay ở `u` 0 (vai), 0,5 (khuỷu), 1 (tâm bàn tay), khuỷu bo tròn. Khuỷu luôn ở giữa nên gấu áo, băng tay nằm
  /// đúng khúc của chúng dù cẳng tay dài hay ngắn.
  func sample(_ u: Double, thick: Double) -> Sample {
    let s = Self.shoulder
    func len(_ a: Point, _ b: Point) -> Double { max(0.001, hypot(b.x - a.x, b.y - a.y)) }
    let l1 = len(s, elbow), l2 = len(elbow, hand), r = Self.bend * min(l1, l2), at = u <= 0.5 ? 2 * u * l1 : l1 + (2 * u - 1) * l2
    func along(_ a: Point, _ b: Point, _ k: Double) -> Point { Point(a.x + (b.x - a.x) * k, a.y + (b.y - a.y) * k) }
    let p: Point, d: Point
    if at <= l1 - r {
      p = along(s, elbow, at / l1)
      d = Point(elbow.x - s.x, elbow.y - s.y)
    } else if at >= l1 + r {
      p = along(elbow, hand, (at - l1) / l2)
      d = Point(hand.x - elbow.x, hand.y - elbow.y)
    } else {
      let k = (at - l1 + r) / (2 * r), a = along(s, elbow, 1 - r / l1), b = along(elbow, hand, r / l2)
      p = Point(
        (1 - k) * (1 - k) * a.x + 2 * k * (1 - k) * elbow.x + k * k * b.x,
        (1 - k) * (1 - k) * a.y + 2 * k * (1 - k) * elbow.y + k * k * b.y)
      d = Point(
        (1 - k) * (elbow.x - a.x) + k * (b.x - elbow.x), (1 - k) * (elbow.y - a.y) + k * (b.y - elbow.y))
    }
    let m = max(0.001, hypot(d.x, d.y))
    // vai dày, thon ở cổ tay, bàn tay tròn: cùng số đo với tay của bản vẽ
    let stops: [(Double, Double)] = [(0, 16), (0.3, 14.5), (0.55, 13), (0.75, 12.6), (1, 14.6)]
    var w = stops[stops.count - 1].1
    for i in 1..<stops.count where u <= stops[i].0 {
      let a = stops[i - 1], b = stops[i], k = (u - a.0) / (b.0 - a.0), e = k * k * (3 - 2 * k)
      w = a.1 + (b.1 - a.1) * e
      break
    }
    return Sample(p: p, n: Point(-d.y / m, d.x / m), w: w * thick)
  }

  /// Hình tay từ `from` tới `to`; `grow` cho vải phủ ngoài. Đầu 0 và 1 bo tròn, chỗ cắt giữa tay thì hơi cong.
  func ribbon(_ from: Double, _ to: Double, thick: Double, grow: Double = 0, mirrored: Bool, closed: Bool = true, roundStart: Bool = false) -> String {
    let n = max(4, Int(((to - from) * 26).rounded(.up)))
    let line = spine((0...n).map { from + (to - from) * Double($0) / Double(n) }, thick: thick)
    var pts: [Point] = line.map { Point($0.p.x + $0.n.x * ($0.w + grow), $0.p.y + $0.n.y * ($0.w + grow)) }
    pts += Self.cap(line[line.count - 1], round: to >= 1, grow: grow)
    pts += line.reversed().map { Point($0.p.x - $0.n.x * ($0.w + grow), $0.p.y - $0.n.y * ($0.w + grow)) }
    if closed, from <= 0 || roundStart {
      let s = line[0]
      pts += Self.cap(Sample(p: s.p, n: Point(-s.n.x, -s.n.y), w: s.w), round: true, grow: grow)
    }
    return Self.path(pts, mirrored: mirrored, closed: closed)
  }

  /// Các điểm trên trục tay, chèn thêm chỗ tay gập gắt để mép khuỷu tròn chứ không gãy cạnh.
  private func spine(_ us: [Double], thick: Double) -> [Sample] {
    var out = [sample(us[0], thick: thick)]
    func add(_ a: Double, _ b: Double, _ depth: Int) {
      let p = out[out.count - 1], q = sample(b, thick: thick)
      if depth < 7, p.n.x * q.n.x + p.n.y * q.n.y < 0.985 {
        let mid = (a + b) / 2
        add(a, mid, depth + 1)
        add(mid, b, depth + 1)
      } else {
        out.append(q)
      }
    }
    for i in 1..<us.count { add(us[i - 1], us[i], 0) }
    return out
  }

  /// Một đường ngang tay ở `u` (gấu áo, vạch băng tay), cong theo khối tròn của tay.
  func hem(_ u: Double, thick: Double, grow: Double, mirrored: Bool) -> String {
    let s = sample(u, thick: thick)
    let ends = [Point(s.p.x + s.n.x * (s.w + grow), s.p.y + s.n.y * (s.w + grow))]
      + Self.cap(s, round: false, grow: grow) + [Point(s.p.x - s.n.x * (s.w + grow), s.p.y - s.n.y * (s.w + grow))]
    return Self.path(ends, mirrored: mirrored, closed: false)
  }

  /// The shoulder muscle: one smooth slope from under the chin to the upper arm. Without it the wide shoulders of the
  /// higher ranks stick out as a step next to the cheek whenever the arm is bent or raised.
  ///
  /// Khối vai: một dốc liền từ dưới cằm tới bắp tay (Kiệt 24/12, soi vai và cổ ở mọi cấp). `build` 0…1 như
  /// `KoaRender.rankBuild`; cầu vai của thân lấy đúng số của `rank_torso` trong `tools/koa-wardrobe/build.py`.
  func shoulderCap(build: Double, thick: Double, to: Double, grow: Double = 0, mirrored: Bool) -> String {
    let half = build == 0 ? 38 : 40 + 20 * build
    var pts = [Point(104, 156 - grow), Point(104, 186), Point(120 - half + 4 - grow, 160 - 3 * build - grow * 1.6), Point(120 - half - grow * 1.2, 167 - grow)]
    for i in 0...8 {
      let s = sample(to * Double(i) / 8, thick: thick), w = s.w + grow
      pts += [Point(s.p.x + s.n.x * w, s.p.y + s.n.y * w), Point(s.p.x - s.n.x * w, s.p.y - s.n.y * w)]
    }
    return Self.path(Self.hull(pts), mirrored: mirrored, closed: true)
  }

  /// Bao lồi (Andrew).
  static func hull(_ pts: [Point]) -> [Point] {
    let p = pts.sorted { ($0.x, $0.y) < ($1.x, $1.y) }
    func half(_ ps: [Point]) -> [Point] {
      var out: [Point] = []
      for q in ps {
        while out.count > 1 {
          let a = out[out.count - 2], b = out[out.count - 1]
          guard (b.x - a.x) * (q.y - a.y) - (b.y - a.y) * (q.x - a.x) <= 0 else { break }
          out.removeLast()
        }
        out.append(q)
      }
      return Array(out.dropLast())
    }
    return half(p) + half(p.reversed())
  }

  private static func cap(_ s: Sample, round: Bool, grow: Double) -> [Point] {
    // chiều đi tới của tay: pháp tuyến quay ngược 90°
    let f = Point(s.n.y, -s.n.x), w = s.w + grow, deep = round ? w : w * 0.22
    return (1..<10).map { i in
      let a = Double(i) / 10 * .pi
      return Point(s.p.x + s.n.x * w * cos(a) + f.x * deep * sin(a), s.p.y + s.n.y * w * cos(a) + f.y * deep * sin(a))
    }
  }

  private static func path(_ pts: [Point], mirrored: Bool, closed: Bool) -> String {
    func f(_ v: Double) -> String { String((v * 100).rounded() / 100) }
    let body = pts.map { "\(f(mirrored ? 240 - $0.x : $0.x)) \(f($0.y))" }.joined(separator: " L ")
    return "M \(body)\(closed ? " Z" : "")"
  }
}

extension KoaArm {
  /// The arm of a performed scene, from its shoulder angle: the forearm bends up a little more than the upper arm.
  ///
  /// Tay của cảnh diễn, từ góc vai (độ): ở ngưỡng `armFlipDeg` trùng tay buông xoay, càng giơ cao cẳng tay càng gập lên.
  static func raised(_ deg: Double) -> KoaArm {
    func turned(_ p: Point, about o: Point, _ d: Double) -> Point {
      let r = d * .pi / 180, dx = p.x - o.x, dy = p.y - o.y
      return Point(o.x + dx * cos(r) - dy * sin(r), o.y + dx * sin(r) + dy * cos(r))
    }
    let up = min(1, max(0, (deg - KoaRender.armFlipDeg) / 40))
    let elbow = turned(rest.elbow, about: shoulder, deg), hand = turned(rest.hand, about: shoulder, deg)
    return KoaArm(elbow: elbow, hand: hand).swung(34 * up)
  }
}

extension KoaRender {
  static let pawKey = "koaPaw"

  /// Where a bent arm is drawn: behind the body like the original arms, or over the clothes and under the chin when the
  /// forearm crosses the chest or rests on the hip. The second kind also leaves a plain `shoulder` stub behind the body.
  ///
  /// Lớp của tay: sau thân như tay gốc, hay trên áo và dưới cằm khi cẳng tay vắt trước ngực / chống hông.
  enum LimbLayer { case behind, shoulder, overTop }

  /// Hai cánh tay của cảnh app, để vẽ ở lớp trên áo.
  private static let armLits: [String: KoaLight.Lit] = {
    var out: [String: KoaLight.Lit] = [:]
    func walk(_ l: KoaLight.Lit) {
      if let b = l.node.bind, b == "armRankL" || b == "armRankR" { out[b] = l } else { l.kids.forEach(walk) }
    }
    KoaLight.nodes.forEach(walk)
    return out
  }()

  /// Tay trên áo, vẽ ngay trước đầu.
  static func armsOverTop(_ c: Context) -> [Element] {
    guard !KoaScene.rn, !c.dress, !c.itemsOnly, c.arms != .only else { return [] }
    if let free = c.limbs {
      return [true, false].flatMap { left -> [Element] in
        guard free.over(left: left), let l = armLits[left ? "armRankL" : "armRankR"] else { return [] }
        return limb(l, left ? free.left : free.right, left: left, c, layer: .overTop)
      }
    }
    guard let g = c.gesture else { return [] }
    return [true, false].flatMap { left -> [Element] in
      guard g.overTop(left: left), let l = armLits[left ? "armRankL" : "armRankR"],
        let arm = g.limb(left: left, amount: c.gestureAmount, t: c.live ? c.t : 0)
      else { return [] }
      return limb(l, arm, left: left, c, layer: .overTop)
    }
  }

  /// Which part of the arm each garment covers, as fractions from shoulder to hand.
  ///
  /// Món nào phủ khúc nào của tay. Món mới có tay áo phải thêm vào đây (`KoaArmTests` kiểm đủ).
  static let armCovers: [String: (from: Double, to: Double, hems: [Double])] = [
    "it_top_tee": (0, 0.47, [0.43]), "it_top_tet": (0, 0.47, [0.42]),
    "it_top_hoodie": (0, 0.84, [0.72]), "it_top_halfzip": (0, 0.84, [0.72]),
    "it_top_polo": (0, 0.47, [0.42]), "it_top_pajama": (0, 0.84, [0.72]), "it_top_coat": (0, 0.84, [0.74]),
    "it_top_chef": (0, 0.84, [0.72]), "it_top_track": (0, 0.84, [0.72]), "it_top_podium": (0, 0.84, [0.72]),
    "it_top_suit": (0, 0.84, [0.78]), "it_top_knit": (0, 0.84, [0.72]), "it_top_train": (0, 0.47, [0.42]),
    "it_hand_wrap": (0.6, 0.84, [0.66, 0.72, 0.78]),
  ]

  /// Màu vải của món áo có tay đang mặc, để cầu vai dưới cằm cũng là vải.
  static func yoke(_ flags: KoaFlags.Flags) -> String? {
    yokes.first { flags[$0.key]?.truthy == true }?.value
  }
  private static let yokes: [String: String] = {
    func fill(_ n: KoaScene.Node) -> String? {
      if n.t == "rect", case .string(let hex)? = n.a?["fill"], KoaLight.isHex(hex) { return hex }
      for k in n.kids ?? [] { if let hex = fill(k) { return hex } }
      return nil
    }
    var out: [String: String] = [:]
    func walk(_ n: KoaScene.Node) {
      if let cond = n.cond, cond.hasPrefix("it_top_"), armCovers[cond] != nil, out[cond] == nil { out[cond] = fill(n) }
      n.kids?.forEach(walk)
    }
    KoaScene.wardrobePayload.nodes.forEach(walk)
    return out
  }()

  /// The bent arm in place of the hanging one. `front` draws only the forearm and hand, for the layer above the head.
  ///
  /// Dùng đúng sơn và đèn của tay gốc (`fur`) và của từng món đồ; chỉ hình là mới.
  static func limb(_ l: KoaLight.Lit, _ arm: KoaArm, left: Bool, _ c: Context, layer: LimbLayer = .behind) -> [Element] {
    let parts = l.kids.first?.kids ?? []
    guard let fur = parts.first(where: { $0.node.id == "arm_left_upper" || $0.node.id == "arm_right_upper" }) else { return [] }
    let rank = (0...5).first { c.flags["rkE\($0)"]?.truthy == true } ?? 0
    let build = rankBuild[rank], thick = 1 + 0.2 * build
    // Lớp trên đầu chỉ vẽ từ khuỷu (bên dưới đã có đúng hình ấy). Lớp trên áo vẽ từ dưới mỏm vai, đầu bo tròn, để dây
    // áo ba lỗ và gáy vẫn thấy.
    let from = c.arms == .only ? arm.forearmStart : layer == .overTop ? 0.2 : 0.0
    let to = layer == .shoulder ? 0.3 : 1.0
    // khối vai nằm sau thân, chỉ vẽ một lần ở lớp dưới
    let joint = c.arms != .only && layer != .overTop, jointTo = 0.44 - 0.2 * arm.tightness
    func props(_ lit: KoaLight.Lit) -> [String: KoaScene.Value] {
      let raw = attrs(lit.node.a, dropOpacity: false)
      return c.flat ? raw : KoaLight.litProps(lit, raw)
    }
    func shape(_ d: String, fill: KoaScene.Value?, stroke: KoaScene.Value? = nil, width: Double = 0, opacity: Double = 1) -> Element {
      var p: [String: KoaScene.Value] = ["d": .string(d), "fill": fill ?? .string("none")]
      if let stroke {
        p["stroke"] = stroke
        p["strokeWidth"] = .number(width)
        p["strokeLinecap"] = .string("round")
        p["strokeLinejoin"] = .string("round")
        p["strokeOpacity"] = .number(opacity)
      }
      return Element("Path", p)
    }
    let skin = c.plush ? KoaScene.Value.string(KoaPlush.limbFur(flat: c.flat, c.tone)) : props(fur)["fill"]
    let edge = KoaScene.Value.string("#8D98A4")
    // Koa không có viền. Chỉ khi tay đè lên thân / má (cùng màu lông) mới có một nét bóng rất nhẹ để tách khối;
    // vẽ trước, sơn sau nên nét chỉ còn ở mép ngoài.
    let line = c.arms == .only || layer == .overTop ? edge : nil
    var out = [
      shape(arm.ribbon(layer == .overTop ? 0.36 : from + 0.08, to, thick: thick, mirrored: !left, closed: false), fill: nil, stroke: line, width: 2.4, opacity: 0.38),
      shape(arm.ribbon(from, to, thick: thick, mirrored: !left, roundStart: layer == .overTop), fill: skin),
    ]
    // đầu bàn tay, cho đồ cảnh vẽ vào tay (`paws`)
    let tip = arm.sample(1, thick: thick), reach = 9.0
    out[1].props[pawKey] = .string(left ? "L" : "R")
    out[1].props["cx"] = .number(left ? tip.p.x + tip.n.y * reach : 240 - tip.p.x - tip.n.y * reach)
    out[1].props["cy"] = .number(tip.p.y - tip.n.x * reach)
    if joint { out.append(shape(arm.shoulderCap(build: build, thick: thick, to: jointTo, mirrored: !left), fill: skin)) }
    if c.plush { out += KoaPlush.limb(arm, from: joint ? jointTo * 0.6 : from, to: to, thick: thick, mirrored: !left, tone: c.tone) }
    for part in parts {
      guard let cond = part.node.cond, c.flags[cond]?.truthy == true, let cover = armCovers[cond], cover.to > from, cover.from < to else { continue }
      var cloth: KoaScene.Value?, trims: [KoaScene.Value] = [], fills: [KoaScene.Value] = []
      func gather(_ x: KoaLight.Lit) {
        if x.node.t == "clipPath" || x.node.t == "defs" { return }
        let p = props(x)
        if x.node.t == "rect", cloth == nil { cloth = p["fill"] }
        if x.node.t == "path" {
          if let s = p["stroke"], s != .string("none") { trims.append(s) }
          if let f = p["fill"], f != .string("none"), x.node.a?["fill"] != .string("#000000") { fills.append(f) }
        }
        x.kids.forEach(gather)
      }
      gather(part)
      guard let cloth, let seam = trims.first else { continue }
      // khuỷu gập gắt: gấu áo ngắn tay rút lên một chút, kẻo chìa ra khỏi cẳng tay đang áp vào
      let up = cover.to < 0.5 ? 0.2 * arm.tightness : 0.0
      let a = max(from, cover.from), b = min(to, cover.to - up)
      if layer != .shoulder {
        out.append(shape(arm.ribbon(max(a, 0.1), b, thick: thick, grow: 1.4, mirrored: !left, closed: false), fill: nil, stroke: seam, width: 2.6))
      }
      out.append(shape(arm.ribbon(a, b, thick: thick, grow: 1.4, mirrored: !left, roundStart: layer == .overTop && a == from), fill: cloth))
      if joint, cover.from == 0 {
        out.append(shape(arm.shoulderCap(build: build, thick: thick, to: min(jointTo, b), grow: 1.4, mirrored: !left), fill: cloth))
      }
      if layer == .shoulder { continue }
      // cổ tay áo dài: khúc bo riêng màu
      if cover.to > 0.8, cover.from == 0, let cuff = fills.first {
        out.append(shape(arm.ribbon(max(from, cover.hems[0]), cover.to, thick: thick, grow: 1.6, mirrored: !left), fill: cuff))
      }
      let hem = trims.first { $0 != seam } ?? seam
      for u in cover.hems.map({ $0 - up }) where u > from {
        out.append(shape(arm.hem(u, thick: thick, grow: 1.2, mirrored: !left), fill: nil, stroke: cover.from > 0 ? seam : hem, width: 1.5, opacity: hem == .string("#FFFFFF") ? 0.2 : 0.9))
      }
    }
    if let g = c.gesture, g.holdsDumbbells, c.load > 0 { out.append(dumbbell(g, at: tip.p, left: left, load: c.load)) }
    return out
  }

  /// A dumbbell in the fist: end-on when the arm is out to the side, lying across the hand when it is curled.
  ///
  /// Tạ đơn trong nắm tay. Nâng sang ngang thì nhìn thấy đầu tạ tròn; cuốn tạ thì hai đầu tạ ở hai bên bàn tay.
  private static func dumbbell(_ g: KoaGesture, at p: KoaArm.Point, left: Bool, load: Double) -> Element {
    let x = left ? p.x : 240 - p.x, y = p.y
    func rect(_ cx: Double, _ w: Double, _ h: Double, _ r: Double, _ fill: String, _ o: Double = 1) -> Element {
      Element("Rect", [
        "x": .number(cx - w / 2), "y": .number(y - h / 2), "width": .number(w), "height": .number(h), "rx": .number(r),
        "fill": .string(fill), "fillOpacity": .number(o),
      ])
    }
    func disc(_ r: Double, _ fill: String, _ o: Double = 1) -> Element {
      Element("Circle", ["cx": .number(x), "cy": .number(y), "r": .number(r), "fill": .string(fill), "fillOpacity": .number(o)])
    }
    let kids: [Element]
    if g == .raise {
      kids = [disc(16.5, "#16181C"), disc(14.6, "#33373F"), disc(9.6, "#9E3A22"), disc(8, "#33373F"), disc(3.6, "#C4C9D0")]
    } else {
      kids = [-1.0, 1].flatMap { s -> [Element] in
        [rect(x + s * 14.5, 4, 8, 1, "#C4C9D0"), rect(x + s * 18.5, 8, 27, 3, "#33373F"), rect(x + s * 25, 6.4, 21, 2.6, "#16181C"),
         rect(x + s * 18.5 - 2.4, 1.6, 22, 0.8, "#FFFFFF", 0.22)]
      }
    }
    return Element("G", ["opacity": .number(load)], kids: kids)
  }
}
