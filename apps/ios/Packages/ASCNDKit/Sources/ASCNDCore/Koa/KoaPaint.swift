import Foundation

/// Koa draw plan: the render tree turned into draw commands.
///
/// Kế hoạch vẽ của Koa (#527, K3): cây phần tử của `KoaRender` → danh sách
/// lệnh vẽ đã giải hết những gì react-native-svg làm ngầm — kế thừa thuộc tính
/// trình bày, `url(#…)` tới dải màu, `clip-path`, độ mờ nhóm, ma trận cộng dồn,
/// path SVG (cả cung `A`) thành đoạn thẳng / bezier, khung bao hình học cho dải
/// theo `objectBoundingBox`.
///
/// Thuần dữ liệu để test được trên Linux; `KoaFigureView` chỉ việc đổ từng lệnh
/// vào `GraphicsContext`.
public enum KoaPaint {
  public typealias Mat = KoaMath.Mat

  public struct Point: Sendable, Hashable {
    public var x: Double
    public var y: Double
    public init(_ x: Double, _ y: Double) {
      self.x = x
      self.y = y
    }
  }

  public enum Segment: Sendable, Hashable {
    case move(Point)
    case line(Point)
    case quad(Point, Point)
    case cubic(Point, Point, Point)
    case close
  }

  public struct Rect: Sendable, Hashable {
    public var x: Double, y: Double, width: Double, height: Double
  }

  public struct RGBA: Sendable, Hashable {
    public var r: Double, g: Double, b: Double, a: Double
  }

  public struct Stop: Sendable, Hashable {
    public var offset: Double
    public var colour: RGBA
  }

  public enum Gradient: Sendable, Hashable {
    /// `bbox` → toạ độ theo khung bao của hình (`objectBoundingBox`).
    case linear(x1: Double, y1: Double, x2: Double, y2: Double, bbox: Bool, stops: [Stop])
    case radial(cx: Double, cy: Double, r: Double, bbox: Bool, stops: [Stop])
  }

  public enum Paint: Sendable, Hashable {
    case none
    case colour(RGBA)
    case gradient(Gradient)
  }

  public struct Style: Sendable, Hashable {
    public var fill: Paint = .colour(RGBA(r: 0, g: 0, b: 0, a: 1))
    public var stroke: Paint = .none
    public var strokeWidth = 1.0
    public var lineCap = "butt"
    public var lineJoin = "miter"
    public var fillOpacity = 1.0
    public var strokeOpacity = 1.0
    public var evenOdd = false
  }

  public struct Shape: Sendable, Hashable {
    public var segments: [Segment]
    /// Khung bao hình học (không tính nét), theo toạ độ của chính hình.
    public var bounds: Rect
    public var style: Style
    /// `opacity` của chính hình.
    public var opacity: Double
    /// Ma trận từ toạ độ của hình về toạ độ `viewBox`.
    public var matrix: Mat
  }

  public struct Clip: Sendable, Hashable {
    public var segments: [Segment]
    public var matrix: Mat
    public var evenOdd: Bool
  }

  /// Một dòng chữ SVG (`<Text>`) — chưa đo được chữ ở Core nên bên vẽ tự đo:
  /// `anchor` canh theo bề rộng đo được, `y` là đường chân chữ.
  public struct Label: Sendable, Hashable {
    public var text: String
    public var x: Double
    public var y: Double
    public var fontSize: Double
    public var fontWeight: Double
    /// `start` / `middle` / `end`.
    public var anchor: String
    public var letterSpacing: Double
    public var style: Style
    public var opacity: Double
    public var matrix: Mat
  }

  public indirect enum Op: Sendable, Hashable {
    case shape(Shape)
    case text(Label)
    /// Một lớp riêng: vẽ `ops` rồi phủ với độ mờ `opacity`, trong vùng `clip`.
    case group(opacity: Double, clip: [Clip]?, ops: [Op])
  }

  // MARK: - Màu

  static let named: [String: RGBA] = [
    "black": RGBA(r: 0, g: 0, b: 0, a: 1), "white": RGBA(r: 1, g: 1, b: 1, a: 1),
    "transparent": RGBA(r: 0, g: 0, b: 0, a: 0),
  ]

  /// `#rgb` / `#rrggbb` / vài tên màu.
  public static func colour(_ s: String) -> RGBA? { colourMemo.value(s) { colourUncached(s) } }

  static let colourMemo = KoaMemo<String, RGBA?>(capacity: 512)

  static func colourUncached(_ s: String) -> RGBA? {
    let t = s.trimmingCharacters(in: .whitespaces)
    if let n = named[t.lowercased()] { return n }
    guard t.first == "#" else { return nil }
    let h = Array(t.dropFirst())
    guard h.count == 3 || h.count == 6, h.allSatisfy({ $0.isHexDigit && $0.isASCII }) else { return nil }
    let w = h.count == 3
    let c = (0..<3).map { i in Double(Int(w ? String([h[i], h[i]]) : String(h[i * 2..<i * 2 + 2]), radix: 16) ?? 0) }
    return RGBA(r: c[0] / 255, g: c[1] / 255, b: c[2] / 255, a: 1)
  }

  static func number(_ v: KoaScene.Value?) -> Double? {
    switch v {
    case .number(let d)?: d
    case .string(let s)?:
      s.hasSuffix("%") ? Double(s.dropLast()).map { $0 / 100 } : Double(s.trimmingCharacters(in: .whitespaces))
    case nil: nil
    }
  }

  // MARK: - Path SVG

  /// Đọc thuộc tính `d`: mọi lệnh tuyệt đối lẫn tương đối của SVG 1.1; cung
  /// thành bezier bậc ba.
  public static func parsePath(_ d: String) -> [Segment] {
    var tokens: [Character] = Array(d)
    tokens.append(" ")
    var i = 0
    func skip() {
      while i < tokens.count, tokens[i] == " " || tokens[i] == "," || tokens[i] == "\n" || tokens[i] == "\t"
        || tokens[i] == "\r"
      {
        i += 1
      }
    }
    func num() -> Double? {
      skip()
      var s = ""
      var seenDot = false, seenExp = false
      while i < tokens.count {
        let ch = tokens[i]
        if ch.isNumber && ch.isASCII {
          s.append(ch)
        } else if (ch == "-" || ch == "+") && (s.isEmpty || s.last == "e" || s.last == "E") {
          s.append(ch)
        } else if ch == "." && !seenDot && !seenExp {
          seenDot = true
          s.append(ch)
        } else if (ch == "e" || ch == "E") && !seenExp && !s.isEmpty {
          seenExp = true
          s.append(ch)
        } else {
          break
        }
        i += 1
      }
      return s.isEmpty ? nil : Double(s)
    }
    func flag() -> Bool? {
      skip()
      guard i < tokens.count, tokens[i] == "0" || tokens[i] == "1" else { return nil }
      defer { i += 1 }
      return tokens[i] == "1"
    }

    var out: [Segment] = []
    var cur = Point(0, 0), start = Point(0, 0)
    var lastCubic: Point?, lastQuad: Point?
    var cmd: Character = " "
    while true {
      skip()
      if i >= tokens.count { break }
      if tokens[i].isLetter {
        cmd = tokens[i]
        i += 1
      } else if cmd == " " {
        break
      }
      let rel = cmd.isLowercase
      func pt(_ x: Double, _ y: Double) -> Point { rel ? Point(cur.x + x, cur.y + y) : Point(x, y) }
      var nextCubic: Point?, nextQuad: Point?
      switch cmd.uppercased() {
      case "M":
        guard let x = num(), let y = num() else { return out }
        cur = pt(x, y)
        start = cur
        out.append(.move(cur))
        cmd = rel ? "l" : "L"  // coordinates after a moveto are linetos
      case "L":
        guard let x = num(), let y = num() else { return out }
        cur = pt(x, y)
        out.append(.line(cur))
      case "H":
        guard let x = num() else { return out }
        cur = Point(rel ? cur.x + x : x, cur.y)
        out.append(.line(cur))
      case "V":
        guard let y = num() else { return out }
        cur = Point(cur.x, rel ? cur.y + y : y)
        out.append(.line(cur))
      case "C":
        guard let a = num(), let b = num(), let c = num(), let d = num(), let e = num(), let f = num() else {
          return out
        }
        let c1 = pt(a, b), c2 = pt(c, d), p = pt(e, f)
        out.append(.cubic(c1, c2, p))
        cur = p
        nextCubic = c2
      case "S":
        guard let c = num(), let d = num(), let e = num(), let f = num() else { return out }
        let c1 = lastCubic.map { Point(2 * cur.x - $0.x, 2 * cur.y - $0.y) } ?? cur
        let c2 = pt(c, d), p = pt(e, f)
        out.append(.cubic(c1, c2, p))
        cur = p
        nextCubic = c2
      case "Q":
        guard let a = num(), let b = num(), let e = num(), let f = num() else { return out }
        let c = pt(a, b), p = pt(e, f)
        out.append(.quad(c, p))
        cur = p
        nextQuad = c
      case "T":
        guard let e = num(), let f = num() else { return out }
        let c = lastQuad.map { Point(2 * cur.x - $0.x, 2 * cur.y - $0.y) } ?? cur
        let p = pt(e, f)
        out.append(.quad(c, p))
        cur = p
        nextQuad = c
      case "A":
        guard let rx = num(), let ry = num(), let rot = num(), let large = flag(), let sweep = flag(),
          let x = num(), let y = num()
        else { return out }
        let p = pt(x, y)
        out += arc(from: cur, to: p, rx: rx, ry: ry, rotation: rot, large: large, sweep: sweep)
        cur = p
      case "Z":
        out.append(.close)
        cur = start
        cmd = " "
      default:
        return out
      }
      lastCubic = nextCubic
      lastQuad = nextQuad
    }
    return out
  }

  /// Cung elip (SVG 1.1 F.6.5–F.6.6) → bezier bậc ba, mỗi khúc ≤ 90°.
  public static func arc(
    from p0: Point, to p1: Point, rx rx0: Double, ry ry0: Double, rotation: Double, large: Bool, sweep: Bool
  ) -> [Segment] {
    if p0 == p1 { return [] }
    var rx = abs(rx0), ry = abs(ry0)
    if rx == 0 || ry == 0 { return [.line(p1)] }
    let phi = rotation * Double.pi / 180
    let cphi = cos(phi), sphi = sin(phi)
    let dx = (p0.x - p1.x) / 2, dy = (p0.y - p1.y) / 2
    let x1p = cphi * dx + sphi * dy, y1p = -sphi * dx + cphi * dy
    let lambda = (x1p * x1p) / (rx * rx) + (y1p * y1p) / (ry * ry)
    if lambda > 1 {
      rx *= lambda.squareRoot()
      ry *= lambda.squareRoot()
    }
    let num = rx * rx * ry * ry - rx * rx * y1p * y1p - ry * ry * x1p * x1p
    let den = rx * rx * y1p * y1p + ry * ry * x1p * x1p
    var coef = den == 0 ? 0 : max(0, num / den).squareRoot()
    if large == sweep { coef = -coef }
    let cxp = coef * rx * y1p / ry, cyp = -coef * ry * x1p / rx
    let cx = cphi * cxp - sphi * cyp + (p0.x + p1.x) / 2
    let cy = sphi * cxp + cphi * cyp + (p0.y + p1.y) / 2
    func angle(_ ux: Double, _ uy: Double, _ vx: Double, _ vy: Double) -> Double {
      atan2(ux * vy - uy * vx, ux * vx + uy * vy)
    }
    let ux = (x1p - cxp) / rx, uy = (y1p - cyp) / ry
    let vx = (-x1p - cxp) / rx, vy = (-y1p - cyp) / ry
    let theta1 = angle(1, 0, ux, uy)
    var delta = angle(ux, uy, vx, vy)
    if !sweep && delta > 0 { delta -= 2 * Double.pi }
    if sweep && delta < 0 { delta += 2 * Double.pi }
    let n = max(1, Int((abs(delta) / (Double.pi / 2) - 1e-9).rounded(.up)))
    let step = delta / Double(n)
    let k = 4.0 / 3.0 * tan(step / 4)
    func onEllipse(_ t: Double) -> Point {
      let x = rx * cos(t), y = ry * sin(t)
      return Point(cphi * x - sphi * y + cx, sphi * x + cphi * y + cy)
    }
    func derivative(_ t: Double) -> Point {
      let x = -rx * sin(t), y = ry * cos(t)
      return Point(cphi * x - sphi * y, sphi * x + cphi * y)
    }
    var out: [Segment] = []
    var t = theta1
    for j in 0..<n {
      let t2 = t + step
      let a = onEllipse(t), b = j == n - 1 ? p1 : onEllipse(t2)
      let da = derivative(t), db = derivative(t2)
      out.append(.cubic(Point(a.x + k * da.x, a.y + k * da.y), Point(b.x - k * db.x, b.y - k * db.y), b))
      t = t2
    }
    return out
  }

  /// Elip bằng bốn bezier bậc ba.
  public static func ellipse(cx: Double, cy: Double, rx: Double, ry: Double) -> [Segment] {
    let k = 0.5522847498307936
    let ox = rx * k, oy = ry * k
    return [
      .move(Point(cx + rx, cy)),
      .cubic(Point(cx + rx, cy + oy), Point(cx + ox, cy + ry), Point(cx, cy + ry)),
      .cubic(Point(cx - ox, cy + ry), Point(cx - rx, cy + oy), Point(cx - rx, cy)),
      .cubic(Point(cx - rx, cy - oy), Point(cx - ox, cy - ry), Point(cx, cy - ry)),
      .cubic(Point(cx + ox, cy - ry), Point(cx + rx, cy - oy), Point(cx + rx, cy)),
      .close,
    ]
  }

  /// Chữ nhật, bo góc theo luật SVG (thiếu một bán kính → bằng cái kia, kẹp
  /// về nửa cạnh).
  public static func rect(x: Double, y: Double, width w: Double, height h: Double, rx: Double?, ry: Double?)
    -> [Segment]
  {
    var a = rx ?? ry ?? 0, b = ry ?? rx ?? 0
    a = min(max(0, a), w / 2)
    b = min(max(0, b), h / 2)
    if a == 0 || b == 0 {
      return [.move(Point(x, y)), .line(Point(x + w, y)), .line(Point(x + w, y + h)), .line(Point(x, y + h)), .close]
    }
    let k = 0.5522847498307936
    let ka: Double = a * k, kb: Double = b * k
    let r: Double = x + w, btm: Double = y + h
    var out: [Segment] = [.move(Point(x + a, y)), .line(Point(r - a, y))]
    out.append(.cubic(Point(r - a + ka, y), Point(r, y + b - kb), Point(r, y + b)))
    out.append(.line(Point(r, btm - b)))
    out.append(.cubic(Point(r, btm - b + kb), Point(r - a + ka, btm), Point(r - a, btm)))
    out.append(.line(Point(x + a, btm)))
    out.append(.cubic(Point(x + a - ka, btm), Point(x, btm - b + kb), Point(x, btm - b)))
    out.append(.line(Point(x, y + b)))
    out.append(.cubic(Point(x, y + b - kb), Point(x + a - ka, y), Point(x + a, y)))
    out.append(.close)
    return out
  }

  /// Khung bao hình học chặt (cực trị thật của bezier, không phải điểm điều khiển).
  public static func bounds(_ segs: [Segment]) -> Rect {
    var minX = Double.infinity, minY = Double.infinity, maxX = -Double.infinity, maxY = -Double.infinity
    func addX(_ v: Double) {
      minX = min(minX, v)
      maxX = max(maxX, v)
    }
    func addY(_ v: Double) {
      minY = min(minY, v)
      maxY = max(maxY, v)
    }
    func add(_ p: Point) {
      addX(p.x)
      addY(p.y)
    }
    func roots(_ a: Double, _ b: Double, _ c: Double) -> [Double] {
      if abs(a) < 1e-12 { return abs(b) < 1e-12 ? [] : [-c / b] }
      let d = b * b - 4 * a * c
      if d < 0 { return [] }
      let s = d.squareRoot()
      return [(-b + s) / (2 * a), (-b - s) / (2 * a)]
    }
    var cur = Point(0, 0), start = Point(0, 0)
    for s in segs {
      switch s {
      case .move(let p):
        cur = p
        start = p
        add(p)
      case .line(let p):
        add(p)
        cur = p
      case .quad(let c, let p):
        add(p)
        for (a0, a1, a2, isX) in [(cur.x, c.x, p.x, true), (cur.y, c.y, p.y, false)] {
          let den = a0 - 2 * a1 + a2
          guard den != 0 else { continue }
          let t = (a0 - a1) / den
          guard t > 0 && t < 1 else { continue }
          let u: Double = 1 - t
          let v: Double = u * u * a0 + 2.0 * u * t * a1 + t * t * a2
          isX ? addX(v) : addY(v)
        }
        cur = p
      case .cubic(let c1, let c2, let p):
        add(p)
        for (p0, p1, p2, p3, isX) in [(cur.x, c1.x, c2.x, p.x, true), (cur.y, c1.y, c2.y, p.y, false)] {
          // B'(t) / 3 = a t² + b t + c
          let a: Double = 3.0 * (p1 - p2) + p3 - p0
          let b: Double = 2.0 * (p0 - 2.0 * p1 + p2)
          let c: Double = p1 - p0
          for t in roots(a, b, c) where t > 0 && t < 1 {
            let u: Double = 1 - t
            let w0: Double = u * u * u * p0
            let w1: Double = 3.0 * u * u * t * p1
            let w2: Double = 3.0 * u * t * t * p2
            let w3: Double = t * t * t * p3
            let v: Double = w0 + w1 + w2 + w3
            isX ? addX(v) : addY(v)
          }
        }
        cur = p
      case .close:
        cur = start
      }
    }
    if !minX.isFinite { return Rect(x: 0, y: 0, width: 0, height: 0) }
    return Rect(x: minX, y: minY, width: maxX - minX, height: maxY - minY)
  }

  /// Mọi path của cảnh, đọc một lần.
  static let pathCache: [String: [Segment]] = {
    var m: [String: [Segment]] = [:]
    func walk(_ ns: [KoaScene.Node]) {
      for n in ns {
        if case .string(let d)? = n.a?["d"], m[d] == nil { m[d] = parsePath(d) }
        walk(n.kids ?? [])
      }
    }
    walk(KoaScene.wardrobePayload.nodes)
    walk(KoaScene.rnPayload.nodes)
    m[KoaMath.smilePath] = parsePath(KoaMath.smilePath)
    return m
  }()

  static func segments(_ e: KoaRender.Element) -> [Segment]? {
    let p = e.props
    switch e.tag {
    case "Path":
      guard case .string(let d)? = p["d"] else { return nil }
      return pathCache[d] ?? parsePath(d)
    case "Ellipse":
      return ellipse(
        cx: number(p["cx"]) ?? 0, cy: number(p["cy"]) ?? 0, rx: number(p["rx"]) ?? 0, ry: number(p["ry"]) ?? 0)
    case "Circle":
      let r = number(p["r"]) ?? 0
      return ellipse(cx: number(p["cx"]) ?? 0, cy: number(p["cy"]) ?? 0, rx: r, ry: r)
    case "Rect":
      return rect(
        x: number(p["x"]) ?? 0, y: number(p["y"]) ?? 0, width: number(p["width"]) ?? 0,
        height: number(p["height"]) ?? 0, rx: number(p["rx"]), ry: number(p["ry"]))
    case "Line":
      return [
        .move(Point(number(p["x1"]) ?? 0, number(p["y1"]) ?? 0)),
        .line(Point(number(p["x2"]) ?? 0, number(p["y2"]) ?? 0)),
      ]
    default:
      return nil
    }
  }

  // MARK: - Kế hoạch

  struct Defs {
    var gradients: [String: Gradient] = [:]
    var clips: [String: [KoaRender.Element]] = [:]
  }

  static func collect(_ e: KoaRender.Element, into d: inout Defs) {
    switch e.tag {
    case "LinearGradient", "RadialGradient":
      guard case .string(let id)? = e.props["id"] else { return }
      let p = e.props
      let bbox = p["gradientUnits"] != .string("userSpaceOnUse")
      var stops: [Stop] = []
      for k in e.kids where k.tag == "Stop" {
        var c = RGBA(r: 0, g: 0, b: 0, a: 1)
        if case .string(let t)? = k.props["stopColor"], let parsed = colour(t) { c = parsed }
        let alpha: Double = number(k.props["stopOpacity"]) ?? 1
        c.a *= alpha
        let offset: Double = number(k.props["offset"]) ?? 0
        stops.append(Stop(offset: min(1, max(0, offset)), colour: c))
      }
      let g: Gradient
      if e.tag == "LinearGradient" {
        let x1: Double = number(p["x1"]) ?? 0
        let y1: Double = number(p["y1"]) ?? 0
        let x2: Double = number(p["x2"]) ?? (bbox ? 1 : 0)
        let y2: Double = number(p["y2"]) ?? 0
        g = .linear(x1: x1, y1: y1, x2: x2, y2: y2, bbox: bbox, stops: stops)
      } else {
        let cx: Double = number(p["cx"]) ?? 0.5
        let cy: Double = number(p["cy"]) ?? 0.5
        let r: Double = number(p["r"]) ?? 0.5
        g = .radial(cx: cx, cy: cy, r: r, bbox: bbox, stops: stops)
      }
      d.gradients[id] = g
    case "ClipPath":
      if case .string(let id)? = e.props["id"] { d.clips[id] = e.kids }
    default:
      for k in e.kids { collect(k, into: &d) }
    }
  }

  static func ref(_ v: KoaScene.Value?) -> String? {
    guard case .string(let s)? = v, s.hasPrefix("url(#"), s.hasSuffix(")") else { return nil }
    return String(s.dropFirst(5).dropLast())
  }

  static func paint(_ v: KoaScene.Value?, _ defs: Defs, inherited: Paint) -> Paint {
    guard let v else { return inherited }
    if let id = ref(v) { return defs.gradients[id].map { .gradient($0) } ?? .none }
    guard case .string(let s) = v else { return inherited }
    if s == "none" { return .none }
    return colour(s).map { .colour($0) } ?? inherited
  }

  static func style(_ p: [String: KoaScene.Value], _ parent: Style, _ defs: Defs) -> Style {
    var s = parent
    s.fill = paint(p["fill"], defs, inherited: parent.fill)
    s.stroke = paint(p["stroke"], defs, inherited: parent.stroke)
    if let w = number(p["strokeWidth"]) { s.strokeWidth = w }
    if case .string(let c)? = p["strokeLinecap"] { s.lineCap = c }
    if case .string(let j)? = p["strokeLinejoin"] { s.lineJoin = j }
    if let o = number(p["fillOpacity"]) { s.fillOpacity = o }
    if let o = number(p["strokeOpacity"]) { s.strokeOpacity = o }
    if case .string(let r)? = p["fillRule"] { s.evenOdd = r == "evenodd" }
    return s
  }

  static func clipShapes(_ kids: [KoaRender.Element], _ m: Mat) -> [Clip] {
    var out: [Clip] = []
    for k in kids {
      let km = k.matrix.map { KoaMath.mul(m, $0) } ?? m
      if let segs = segments(k) {
        out.append(Clip(segments: segs, matrix: km, evenOdd: k.props["clipRule"] == .string("evenodd")))
      } else {
        out += clipShapes(k.kids, km)
      }
    }
    return out
  }

  /// Nhóm có khoá này: ma trận của nhóm chỉ áp lên HÌNH (toạ độ), không áp lên màu / dải đèn — màu vẫn
  /// theo không gian cha. Dùng cho nắp chớp mắt: nắp co theo độ khép, đèn vẫn khớp da đầu.
  public static let geometryOnly = "koaGeometryOnly"

  static func transform(_ segs: [Segment], _ g: Mat) -> [Segment] {
    func t(_ p: Point) -> Point { Point(g[0] * p.x + g[2] * p.y + g[4], g[1] * p.x + g[3] * p.y + g[5]) }
    return segs.map {
      switch $0 {
      case .move(let p): .move(t(p))
      case .line(let p): .line(t(p))
      case .quad(let c, let p): .quad(t(c), t(p))
      case .cubic(let c1, let c2, let p): .cubic(t(c1), t(c2), t(p))
      case .close: .close
      }
    }
  }

  /// `geom`: phép biến đổi hình đang chờ (từ nhóm `geometryOnly` bên ngoài), áp thẳng vào toạ độ của hình;
  /// khi có nó, ma trận vẽ (màu / đèn) dừng ở `m` của cha nhóm ấy.
  static func ops(_ e: KoaRender.Element, _ m: Mat, _ parent: Style, _ defs: Defs, geom: Mat? = nil) -> [Op] {
    switch e.tag {
    case "Defs", "ClipPath", "LinearGradient", "RadialGradient", "Stop": return []
    default: break
    }
    if geom != nil || e.props[geometryOnly] != nil {
      // hình đi theo g = geom · (ma trận của phần tử); màu vẽ trong `m`
      let g = KoaMath.mul(geom ?? KoaMath.identity, e.matrix ?? KoaMath.identity)
      let st = style(e.props, parent, defs)
      let opacity = number(e.props["opacity"]) ?? 1
      if let segs = segments(e) {
        let ts = transform(segs, g)
        return [.shape(Shape(segments: ts, bounds: bounds(ts), style: st, opacity: opacity, matrix: m))]
      }
      let inner = e.kids.flatMap { ops($0, m, st, defs, geom: g) }
      if opacity >= 1 { return inner }
      return inner.isEmpty ? [] : [.group(opacity: opacity, clip: nil, ops: inner)]
    }
    let mm = e.matrix.map { KoaMath.mul(m, $0) } ?? m
    let st = style(e.props, parent, defs)
    let opacity = number(e.props["opacity"]) ?? 1
    // `clip-path` theo toạ độ của chính phần tử (sau transform của nó)
    let clip = ref(e.props["clipPath"]).flatMap { defs.clips[$0] }.map { clipShapes($0, mm) }
    if e.tag == "Text" {
      guard case .string(let text)? = e.props["text"], !text.isEmpty else { return [] }
      let weight: Double
      switch e.props["fontWeight"] {
      case .string("bold")?: weight = 700
      default: weight = number(e.props["fontWeight"]) ?? 400
      }
      var anchor = "start"
      if case .string(let a)? = e.props["textAnchor"] { anchor = a }
      let label = Label(
        text: text, x: number(e.props["x"]) ?? 0, y: number(e.props["y"]) ?? 0,
        fontSize: number(e.props["fontSize"]) ?? 16, fontWeight: weight, anchor: anchor,
        letterSpacing: number(e.props["letterSpacing"]) ?? 0, style: st, opacity: opacity, matrix: mm)
      let op = Op.text(label)
      return clip.map { [.group(opacity: 1, clip: $0, ops: [op])] } ?? [op]
    }
    if let segs = segments(e) {
      let shape = Op.shape(Shape(segments: segs, bounds: bounds(segs), style: st, opacity: opacity, matrix: mm))
      return clip.map { [.group(opacity: 1, clip: $0, ops: [shape])] } ?? [shape]
    }
    let inner = e.kids.flatMap { ops($0, mm, st, defs) }
    if opacity >= 1 && clip == nil { return inner }
    if inner.isEmpty { return [] }
    return [.group(opacity: opacity, clip: clip, ops: inner)]
  }

  /// Cả hình, theo toạ độ `viewBox` (240 × 300).
  public static func plan(_ root: KoaRender.Element) -> [Op] {
    var defs = Defs()
    collect(root, into: &defs)
    return root.kids.flatMap { ops($0, KoaMath.identity, Style(), defs) }
  }

  /// `meet` cho một `viewBox` bất kỳ: tỉ lệ nhỏ hơn của hai chiều, canh giữa
  /// ngang; dọc canh giữa (`xMidYMid`, mặc định của SVG) hoặc chạm đáy (`YMax`).
  public static func fit(
    width: Double, height: Double, viewWidth: Double, viewHeight: Double, bottom: Bool = false
  ) -> Mat {
    let s = min(width / viewWidth, height / viewHeight)
    let dy = bottom ? height - viewHeight * s : (height - viewHeight * s) / 2
    return [s, 0, 0, s, (width - viewWidth * s) / 2, dy]
  }

  /// `preserveAspectRatio="xMidYMax meet"`: tỉ lệ và độ dời để `viewBox` vừa
  /// khung `width × height`, canh giữa ngang, chạm đáy.
  public static func viewport(width: Double, height: Double) -> Mat {
    let s = min(width / KoaMath.width, height / KoaMath.height)
    return [s, 0, 0, s, (width - KoaMath.width * s) / 2, height - KoaMath.height * s]
  }

  /// The box around everything a plan really shows, in `viewBox` coordinates: clips cut it, invisible shapes do not
  /// count.
  ///
  /// Khung ôm phần nhìn thấy của một kế hoạch vẽ, để đặt món đồ vào giữa ô.
  public static func extent(_ ops: [Op]) -> Rect? {
    var box: (Double, Double, Double, Double)?
    func cover(_ segs: [Segment], _ r: Rect, _ m: Mat) -> (Double, Double, Double, Double) {
      // hình xoay: đi theo từng điểm của nét (góc của khung bao xoay thì rộng hơn hình thật)
      var points = [Point(r.x, r.y), Point(r.x + r.width, r.y), Point(r.x, r.y + r.height), Point(r.x + r.width, r.y + r.height)]
      if abs(m[1]) > 0.01 || abs(m[2]) > 0.01 {
        points = segs.flatMap { seg -> [Point] in
          switch seg {
          case .move(let p), .line(let p): [p]
          case .quad(let c, let p): [c, p]
          case .cubic(let c, let d, let p): [c, d, p]
          case .close: []
          }
        }
      }
      var out = (Double.infinity, Double.infinity, -Double.infinity, -Double.infinity)
      for p in points {
        let px = m[0] * p.x + m[2] * p.y + m[4], py = m[1] * p.x + m[3] * p.y + m[5]
        out = (min(out.0, px), min(out.1, py), max(out.2, px), max(out.3, py))
      }
      return out
    }
    func walk(_ ops: [Op], _ window: (Double, Double, Double, Double)) {
      for op in ops {
        switch op {
        case .text: continue
        case .shape(let s):
          let fill = s.style.fill != .none && s.style.fillOpacity > 0.3, stroke = s.style.stroke != .none && s.style.strokeOpacity > 0.3
          guard s.opacity > 0.3, fill || stroke else { continue }
          var b = cover(s.segments, s.bounds, s.matrix)
          b = (max(b.0, window.0), max(b.1, window.1), min(b.2, window.2), min(b.3, window.3))
          guard b.2 > b.0 || b.3 > b.1, b.2 >= b.0, b.3 >= b.1 else { continue }
          box = box.map { (min($0.0, b.0), min($0.1, b.1), max($0.2, b.2), max($0.3, b.3)) } ?? b
        case .group(let opacity, let clip, let inner):
          guard opacity > 0.3 else { continue }
          var w = window
          for c in clip ?? [] {
            let b = cover(c.segments, bounds(c.segments), c.matrix)
            w = (max(w.0, b.0), max(w.1, b.1), min(w.2, b.2), min(w.3, b.3))
          }
          walk(inner, w)
        }
      }
    }
    walk(ops, (0, 0, KoaMath.width, KoaMath.height))
    return box.map { Rect(x: $0.0, y: $0.1, width: $0.2 - $0.0, height: $0.3 - $0.1) }
  }
}
