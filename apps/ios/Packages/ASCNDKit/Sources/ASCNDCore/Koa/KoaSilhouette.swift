import Foundation

/// The outline of Koa exactly as drawn in one frame, cut into thin horizontal strips.
///
/// A touch counts as touching Koa only when it lands on this shape: the gaps between ear and arm, between the legs and in
/// the corners of the picture belong to the room behind. Strips, instead of one merged path, because Koa is many
/// overlapping shapes drawn in both directions, which would cancel out inside a single path.
///
/// Hình bóng Koa của đúng khung đang vẽ (Kiệt 24/12: "bắt buộc phải chạm chính xác vào koa"), toạ độ 240 × 300.
public struct KoaSilhouette: Sendable {
  public struct Strip: Sendable, Hashable { public let y: Double, from: Double, to: Double }
  public static let step = 3.0
  /// Đầu ngón tay không phải một điểm: cho lệch chừng này quanh mép.
  public static let reach = 6.0
  public let strips: [Strip]

  public init(_ options: KoaRender.Options) {
    var o = options
    o.size = 240
    o.groundShadow = false
    o.arms = .all
    var rows: [Int: [ClosedRange<Double>]] = [:]
    Self.fill(KoaPaint.plan(KoaRender.figure(o)), clip: nil, into: &rows)
    strips = rows.keys.sorted().flatMap { r in
      Self.merged(rows[r]!).map { Strip(y: Double(r) * Self.step, from: $0.lowerBound, to: $0.upperBound) }
    }
  }

  public func contains(x: Double, y: Double, reach: Double = Self.reach) -> Bool {
    strips.contains { abs($0.y - y) <= Self.step / 2 + reach && x >= $0.from - reach && x <= $0.to + reach }
  }

  // MARK: - Dựng

  private typealias Rows = [Int: [ClosedRange<Double>]]

  private static func fill(_ ops: [KoaPaint.Op], clip: Rows?, into rows: inout Rows) {
    for op in ops {
      switch op {
      case .text: continue
      case .group(let opacity, let clips, let kids):
        guard opacity > 0.3 else { continue }
        guard let clips else {
          fill(kids, clip: clip, into: &rows)
          continue
        }
        var own: Rows = [:]
        for c in clips { spans(c.segments, c.matrix, evenOdd: c.evenOdd).forEach { own[$0.key, default: []] += $0.value } }
        fill(kids, clip: clip.map { crossed(own, $0) } ?? own.mapValues(merged), into: &rows)
      case .shape(let s):
        guard s.opacity * s.style.fillOpacity > 0.3, solid(s.style.fill) else { continue }
        var got = spans(s.segments, s.matrix, evenOdd: s.style.evenOdd)
        if let clip { got = crossed(got, clip) }
        got.forEach { rows[$0.key, default: []] += $0.value }
      }
    }
  }

  /// Quầng sáng, bóng mờ (dải màu tan về trong suốt) không phải thân Koa.
  private static func solid(_ p: KoaPaint.Paint) -> Bool {
    switch p {
    case .none: false
    case .colour(let c): c.a > 0.3
    case .gradient(.linear(_, _, _, _, _, let stops)), .gradient(.radial(_, _, _, _, let stops)): stops.allSatisfy { $0.colour.a > 0.3 }
    }
  }

  private static func merged(_ all: [ClosedRange<Double>]) -> [ClosedRange<Double>] {
    var out: [ClosedRange<Double>] = []
    for r in all.sorted(by: { $0.lowerBound < $1.lowerBound }) {
      if let last = out.last, r.lowerBound <= last.upperBound + 0.5 {
        out[out.count - 1] = last.lowerBound...max(last.upperBound, r.upperBound)
      } else {
        out.append(r)
      }
    }
    return out
  }

  private static func crossed(_ a: Rows, _ b: Rows) -> Rows {
    var out: Rows = [:]
    for (k, left) in a {
      guard let right = b[k] else { continue }
      for l in left { for r in right where l.overlaps(r) { out[k, default: []].append(l.clamped(to: r)) } }
    }
    return out
  }

  /// Các đoạn nằm trong hình trên từng hàng ngang.
  private static func spans(_ segments: [KoaPaint.Segment], _ m: KoaMath.Mat, evenOdd: Bool) -> Rows {
    var hits: [Int: [(x: Double, way: Int)]] = [:]
    func edge(_ a: KoaPaint.Point, _ b: KoaPaint.Point) {
      guard a.y != b.y else { return }
      let lo = min(a.y, b.y), hi = max(a.y, b.y)
      guard hi > -400, lo < 700 else { return }
      var r = Int((lo / step).rounded(.up))
      while Double(r) * step < hi {
        let k = (Double(r) * step - a.y) / (b.y - a.y)
        hits[r, default: []].append((a.x + (b.x - a.x) * k, b.y > a.y ? 1 : -1))
        r += 1
      }
    }
    func at(_ p: KoaPaint.Point) -> KoaPaint.Point { KoaPaint.Point(m[0] * p.x + m[2] * p.y + m[4], m[1] * p.x + m[3] * p.y + m[5]) }
    func mid(_ a: KoaPaint.Point, _ b: KoaPaint.Point, _ k: Double) -> KoaPaint.Point { KoaPaint.Point(a.x + (b.x - a.x) * k, a.y + (b.y - a.y) * k) }
    var start = KoaPaint.Point(0, 0), here = start
    let parts = 8
    for s in segments {
      switch s {
      case .move(let p):
        edge(here, start)
        start = at(p)
        here = start
      case .line(let p):
        edge(here, at(p))
        here = at(p)
      case .quad(let c, let p):
        let a = here, c = at(c), b = at(p)
        for i in 1...parts {
          let k = Double(i) / Double(parts), q = mid(mid(a, c, k), mid(c, b, k), k)
          edge(here, q)
          here = q
        }
      case .cubic(let c, let d, let p):
        let a = here, c = at(c), d = at(d), b = at(p)
        for i in 1...parts {
          let k = Double(i) / Double(parts), u = mid(c, d, k), q = mid(mid(mid(a, c, k), u, k), mid(u, mid(d, b, k), k), k)
          edge(here, q)
          here = q
        }
      case .close:
        edge(here, start)
        here = start
      }
    }
    edge(here, start)
    var out: Rows = [:]
    for (r, all) in hits {
      let xs = all.sorted { $0.x < $1.x }
      var wind = 0
      for i in 0..<max(0, xs.count - 1) {
        wind += evenOdd ? 1 : xs[i].way
        if evenOdd ? wind % 2 != 0 : wind != 0, xs[i + 1].x > xs[i].x { out[r, default: []].append(xs[i].x...xs[i + 1].x) }
      }
    }
    return out
  }
}
