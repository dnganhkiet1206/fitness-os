import Foundation

/// Volume and fur for Koa: soft shading that turns each part into a rounded form, a contact shadow where the head sits on the
/// body, and short fur strokes that follow the form. The outline of the drawing does not change.
///
/// Off by default (`KoaRender.Options.plush`) until the owner approves the look. The shading is transparent wherever two parts of
/// the same skin meet (shoulders, eyelids), so no seam can show.
///
/// Koa có khối và lông (Kiệt 24/12/2026: "koa hiện tại nhìn phẳng lì k có độ khối và texture vẽ lại cho nổi bật và đẹp hơn").
/// MẪU CHỜ DUYỆT, mặc định tắt. Mọi lớp bóng đều về 0 ở chỗ các mảnh cùng da nối nhau (vai, mí mắt) nên không lộ mối nối.
enum KoaPlush {
  typealias Element = KoaRender.Element
  typealias Value = KoaScene.Value

  static let shade = "#36405E", light = "#FFFFFF", warm = "#FBFCFF"

  /// Các lượt vẽ phủ lên mảnh: bóng, sáng, sợi lông.
  static func coat(_ id: String, shape: String, props: [String: Value], flat: Bool) -> [Element] {
    let k = flat ? 1.0 : 1.05
    func over(_ paint: Element) -> [Element] {
      var p = props
      p["fill"] = .string("url(#\(name(paint)))"); p["stroke"] = .string("none")
      return [Element("Defs", kids: [paint]), Element(shape, p)]
    }
    func ball(_ n: String, _ x: Double, _ y: Double, _ r: Double, _ c: String, _ s: [(Double, Double)]) -> [Element] { over(radial("plush-\(id)-\(n)", x, y, r, c, s.map { ($0.0, $0.1 * k) })) }
    func slope(_ n: String, _ a: (Double, Double), _ b: (Double, Double), _ c: String, _ s: [(Double, Double)]) -> [Element] { over(linear("plush-\(id)-\(n)", a, b, c, s.map { ($0.0, $0.1 * k) })) }
    var after: [Element] = []
    switch id {
    case "head_front":
      after += ball("form", 126, 88, 96, shade, [(0, 0), (0.62, 0), (0.8, 0.12), (0.93, 0.32), (1, 0.44)])
      after += slope("chin", (120, 138), (120, 169), shade, [(0, 0), (0.5, 0.08), (1, 0.34)])
      after += ball("top", 134, 52, 50, warm, [(0, 0.62), (0.45, 0.3), (1, 0)])
      for (n, x) in [("cheekL", 62.0), ("cheekR", 178)] { after += ball(n, x, 128, 24, warm, [(0, 0.3), (0.5, 0.14), (1, 0)]) }
    case "ear_left", "ear_right":
      let s = id == "ear_left" ? 1.0 : -1.0
      func x(_ v: Double) -> Double { 120 + s * (v - 120) }
      after += ball("tuck", 120, 96, 92, shade, [(0, 0.55), (0.66, 0.5), (0.86, 0.16), (1, 0)])
      after += slope("low", (120, 62), (120, 106), shade, [(0, 0), (1, 0.36)])
      after += ball("top", x(48) + 5, 24, 34, warm, [(0, 0.6), (0.5, 0.24), (1, 0)])
    case "ear_left_inner", "ear_right_inner":
      let cx = id == "ear_left_inner" ? 58.0 : 182
      after += ball("well", cx + 2, 60, 32, "#E7A9A6", [(0, 0.55), (0.6, 0.32), (1, 0)])
      after += slope("lip", (120, 27), (120, 52), shade, [(0, 0.42), (0.5, 0.12), (1, 0)])
    case "torso_front":
      after += slope("neck", (120, 158), (120, 190), shade, [(0, 0.5), (0.4, 0.26), (1, 0)])
      for (n, x) in [("sideL", 58.0), ("sideR", 182)] { after += ball(n, x, 246, 52, shade, [(0, 0.46), (0.5, 0.26), (1, 0)]) }
      after += slope("low", (120, 250), (120, 281), shade, [(0, 0), (1, 0.4)])
    case "belly":
      after += ball("round", 126, 218, 46, light, [(0, 0.62), (0.55, 0.26), (1, 0)])
      after += ball("edge", 122, 222, 50, shade, [(0, 0), (0.62, 0), (0.86, 0.14), (1, 0.28)])
    case "arm_left_upper", "arm_right_upper":
      let s = id == "arm_left_upper" ? 1.0 : -1.0
      func x(_ v: Double) -> Double { 120 + s * (v - 120) }
      after += slope("in", (x(90), 218), (x(58), 198), shade, [(0, 0.5), (0.45, 0.2), (1, 0)])
      after += ball("paw", x(47), 224, 26, warm, [(0, 0.42), (0.5, 0.18), (1, 0)])
      after += slope("low", (x(60), 220), (x(52), 246), shade, [(0, 0), (1, 0.4)])
    case "leg_left_lower", "leg_right_lower":
      let cx = id == "leg_left_lower" ? 94.0 : 146
      after += slope("under", (120, 254), (120, 279), shade, [(0, 0.55), (0.5, 0.24), (1, 0)])
      after += ball("toe", cx + 3, 279, 22, warm, [(0, 0.42), (0.5, 0.18), (1, 0)])
      after += slope("sole", (120, 282), (120, 294), shade, [(0, 0), (1, 0.42)])
    case "nose":
      after += ball("round", 125, 97, 26, light, [(0, 0.42), (0.35, 0.16), (1, 0)])
      after += slope("low", (120, 104), (120, 127), "#10151F", [(0, 0), (1, 0.55)])
    case "crown":
      // chỏm tóc và mảng nối trán nằm trên đầu: cùng vệt sáng với đầu
      after += ball("top", 134, 52, 50, warm, [(0, 0.62), (0.45, 0.3), (1, 0)])
    default: return []
    }
    if let f = fur[id] {
      after.append(hair(f.dark, shade, f.width, flat ? 0.24 : 0.3))
      after.append(hair(f.light, light, f.width, flat ? 0.62 : 0.3))
    }
    return after
  }

  private static func name(_ e: Element) -> String { if case .string(let s)? = e.props["id"] { return s }; return "" }

  private static func hair(_ d: String, _ c: String, _ w: Double, _ a: Double) -> Element {
    Element("Path", ["d": .string(d), "fill": .string("none"), "stroke": .string(c), "strokeWidth": .number(w), "strokeLinecap": .string("round"), "opacity": .number(a)])
  }

  private static func radial(_ id: String, _ x: Double, _ y: Double, _ r: Double, _ c: String, _ s: [(Double, Double)]) -> Element {
    Element("RadialGradient", ["id": .string(id), "gradientUnits": .string("userSpaceOnUse"), "cx": .number(x), "cy": .number(y), "r": .number(r)], kids: s.map { KoaRender.stop($0.0, c, min(1, $0.1)) })
  }

  private static func linear(_ id: String, _ a: (Double, Double), _ b: (Double, Double), _ c: String, _ s: [(Double, Double)]) -> Element {
    Element(
      "LinearGradient", ["id": .string(id), "gradientUnits": .string("userSpaceOnUse"), "x1": .number(a.0), "y1": .number(a.1), "x2": .number(b.0), "y2": .number(b.1)],
      kids: s.map { KoaRender.stop($0.0, c, min(1, $0.1)) })
  }

  // MARK: - Lông

  struct Fur: Sendable { var dark: String, light: String, width: Double }

  /// Lông của từng mảnh, dựng một lần: sợi ngắn và mảnh, mọc theo hướng khối cong ra ngoài và rủ xuống, dày ở rìa và
  /// thưa dần vào giữa; chừa quanh mắt mũi miệng.
  static let fur: [String: Fur] = {
    func inside(_ d: String) -> (Double, Double) -> Bool {
      var pts: [(Double, Double)] = [], at = (0.0, 0.0)
      for s in KoaPaint.parsePath(d) {
        switch s {
        case .move(let p), .line(let p): pts.append((p.x, p.y)); at = (p.x, p.y)
        case .cubic(let a, let b, let e):
          for i in 1...8 {
            let t = Double(i) / 8, u = 1 - t
            pts.append((u * u * u * at.0 + 3 * u * u * t * a.x + 3 * u * t * t * b.x + t * t * t * e.x, u * u * u * at.1 + 3 * u * u * t * a.y + 3 * u * t * t * b.y + t * t * t * e.y))
          }
          at = (e.x, e.y)
        default: break
        }
      }
      return { x, y in
        var hit = false, j = pts.count - 1
        for i in pts.indices {
          let a = pts[i], b = pts[j]
          if (a.1 > y) != (b.1 > y), x < (b.0 - a.0) * (y - a.1) / (b.1 - a.1) + a.0 { hit.toggle() }
          j = i
        }
        return hit
      }
    }
    func grow(_ d: String, box: (Double, Double, Double, Double), step: Double, from c: (Double, Double), length: Double, width: Double, droop: Double, keep: (Double, Double) -> Double) -> Fur {
      let has = inside(d)
      var dark = "", pale = "", n = 0
      var y = box.1
      while y < box.3 {
        var x = box.0 + (n % 2 == 0 ? 0 : step / 2)
        while x < box.2 {
          let i = Int(x * 7 + y * 131), px = x + step * 0.7 * (CabinRoom.noise(i, 1) - 0.5), py = y + step * 0.7 * (CabinRoom.noise(i, 2) - 0.5)
          x += step
          guard CabinRoom.noise(i, 3) < keep(px, py) else { continue }
          var vx = px - c.0, vy = py - c.1
          let m = max(0.001, sqrt(vx * vx + vy * vy))
          vx /= m; vy = vy / m + droop
          let q = sqrt(vx * vx + vy * vy); vx /= q; vy /= q
          var tuft = ""
          for j in 0..<1 {
            let o = 0.0, l = length * (0.7 + 0.6 * CabinRoom.noise(i, 5 + j)), bend = 0.9 * (CabinRoom.noise(i, 8) - 0.5)
            let sx = px - vy * o, sy = py + vx * o, ex = sx + vx * l, ey = sy + vy * l
            // cả sợi phải nằm trong mảnh, chừa mép
            guard has(sx, sy), has(ex + vx * 1.4, ey + vy * 1.4), has(sx - vx * 2, sy - vy * 2) else { continue }
            tuft += String(format: "M%.1f %.1fQ%.1f %.1f %.1f %.1f", sx, sy, sx + vx * l * 0.5 - vy * bend * l * 0.4, sy + vy * l * 0.5 + vx * bend * l * 0.4, ex, ey)
          }
          // sáng ở phía hứng nắng (trên, phải), tối ở phía khuất
          if CabinRoom.noise(i, 9) < 0.5 + 0.4 * ((px - c.0) / 90 - (py - c.1) / 90) { pale += tuft } else { dark += tuft }
        }
        y += step * 0.8; n += 1
      }
      return Fur(dark: dark, light: pale, width: width)
    }
    func path(_ id: String) -> String {
      func find(_ ns: [KoaScene.Node]) -> String? {
        for n in ns {
          if n.id == id, case .string(let d)? = n.a?["d"] { return d }
          if let k = n.kids, let d = find(k) { return d }
        }
        return nil
      }
      return find(KoaScene.wardrobePayload.nodes) ?? ""
    }
    func edge(_ c: (Double, Double), _ r: (Double, Double), from a: Double, to b: Double) -> (Double, Double) -> Double {
      { x, y in
        let d = sqrt(pow((x - c.0) / r.0, 2) + pow((y - c.1) / r.1, 2))
        return min(1, max(0, (d - a) / (b - a)))
      }
    }
    let face = edge((120, 104), (80, 68), from: 0.72, to: 0.95)
    var out: [String: Fur] = [:]
    out["head_front"] = grow(path("head_front"), box: (40, 34, 200, 168), step: 4.1, from: (120, 92), length: 5.4, width: 0.5, droop: 0.35) { x, y in
      abs(x - 120) < 25 && y < 70 ? 0 : max(face(x, y), y < 60 ? 0.8 : 0)
    }
    for s in ["left", "right"] {
      let cx = s == "left" ? 52.0 : 188, ax = s == "left" ? 56.0 : 184, bx = s == "left" ? 92.0 : 148
      out["ear_\(s)"] = grow(path("ear_\(s)"), box: (cx - 42, 10, cx + 42, 108), step: 4, from: (cx + (s == "left" ? 6 : -6), 56), length: 5, width: 0.5, droop: 0.15) { x, y in edge((ax, 54), (26, 29), from: 0.98, to: 1.05)(x, y) * 0.9 }
      out["ear_\(s)_inner"] = grow(path("ear_\(s)_inner"), box: (cx - 30, 24, cx + 34, 82), step: 4.1, from: (bx, 66), length: 7, width: 0.55, droop: -0.2) { _, _ in 0.6 }
      out["arm_\(s)_upper"] = grow(path("arm_\(s)_upper"), box: (s == "left" ? 34 : 148, 178, s == "left" ? 92 : 206, 242), step: 4.1, from: (s == "left" ? 84 : 156, 170), length: 5, width: 0.5, droop: 0.4) { _, y in y > 186 ? 0.62 : 0 }
      let lx = s == "left" ? 94.0 : 146
      out["leg_\(s)_lower"] = grow(path("leg_\(s)_lower"), box: (lx - 26, 256, lx + 26, 292), step: 4.1, from: (lx, 250), length: 4.4, width: 0.5, droop: 0.4) { _, y in y > 266 ? 0.6 : 0 }
    }
    out["torso_front"] = grow(path("torso_front"), box: (64, 176, 176, 278), step: 4.1, from: (120, 190), length: 5.4, width: 0.5, droop: 0.7) { x, y in
      y > 184 ? edge((120, 226), (38, 44), from: 0.96, to: 1.02)(x, y) * 0.8 : 0
    }
    out["belly"] = grow(path("belly"), box: (84, 188, 156, 270), step: 4.1, from: (120, 196), length: 5.6, width: 0.5, droop: 0.9) { x, y in 0.25 + 0.6 * edge((120, 226), (36, 42), from: 0.4, to: 0.9)(x, y) }
    return out
  }()
}
