import ASCNDCore
import SwiftUI

/// Biển quảng cáo trên nóc nhà của sân thượng (`RoofSign`): chín tấm áp phích, mỗi tấm tự chuyển động, đổi tấm bằng nan
/// xoay hay cuộn áp phích như biển thật ngoài phố. Vẽ trong khung 43 × 54 điểm phòng, gốc ở góc trên trái.
@MainActor enum StudioBillboard {
  static let w = 43.0, h = 54.0
  private static let slats = 7
  private static let cream = Color(hex: "#F1E6D3"), orange = Color(hex: "#E2673A"), navy = Color(hex: "#23304A"), night = Color(hex: "#18203C")
  private static let teal = Color(hex: "#1F4B4A"), amber = Color(hex: "#E2A23A"), ink = Color(hex: "#17302F"), sand = Color(hex: "#F7EEDD")

  static func draw(_ c: inout GraphicsContext, posters: [RoofSign], t: Double, light: Bool, still: Bool) {
    guard let first = posters.first else { return }
    let face = CGRect(x: 0, y: 0, width: w, height: h)
    c.clip(to: Path(face))
    defer { c.fill(Path(face), with: .color(light ? .white.opacity(0.05) : Color(hex: "#0B1030").opacity(0.1))) }
    guard !still else { return poster(&c, first, age: 9, t: 0) }
    let m = RoofSign.moment(t, count: posters.count)
    let now = posters[m.now], next = posters[m.next]
    guard m.turning > 0 else { return poster(&c, now, age: m.age, t: t) }
    let fresh = m.turning * RoofSign.turn
    if m.slats {
      c.fill(Path(face), with: .color(Color(hex: "#12142C")))
      let wide = w / Double(slats)
      for i in 0..<slats {
        let s = RoofSign.slat(i, of: slats, turning: m.turning), x = Double(i) * wide
        guard s.width > 0.02 else { continue }
        var one = c
        one.translateBy(x: x + wide / 2, y: 0)
        one.scaleBy(x: s.width, y: 1)
        one.translateBy(x: -x - wide / 2, y: 0)
        let strip = Path(CGRect(x: x, y: 0, width: wide + 0.1, height: h))
        one.clip(to: strip)
        poster(&one, s.new ? next : now, age: s.new ? fresh : m.age, t: t)
        // nan nghiêng đi thì tối lại
        one.fill(strip, with: .color(.black.opacity(0.5 * (1 - s.width))))
      }
    } else {
      let e = smooth(m.turning), y = (h + 2) * e
      c.fill(Path(face), with: .color(Color(hex: "#12142C")))
      for (p, dy, age) in [(now, -y, m.age), (next, h + 2 - y, fresh)] {
        var one = c
        one.translateBy(x: 0, y: dy)
        one.clip(to: Path(face))
        poster(&one, p, age: age, t: t)
      }
    }
  }

  // MARK: - Từng tấm

  private static func poster(_ c: inout GraphicsContext, _ p: RoofSign, age: Double, t: Double) {
    switch p {
    case .logo: logo(&c, age, t)
    case .clock(let day): clock(&c, day, t)
    case .peak: peak(&c, age, t)
    case .week(let title, let done, let target, let days): week(&c, title, done, target, days, age)
    case .barbell: barbell(&c, age, t)
    case .pulse: pulse(&c, t)
    case .record(let title, let value, let name): record(&c, title, value, name, age)
    case .weather(let kind, let word): weather(&c, kind, word, t)
    case .words(let words): self.words(&c, words, age)
    }
  }

  private static func logo(_ c: inout GraphicsContext, _ age: Double, _ t: Double) {
    let mid = CGPoint(x: w / 2, y: 23)
    fill(&c, cream)
    var rays = Path()
    for i in 0..<12 {
      let a = Double(i) * .pi / 6 + t * 0.12, half = Double.pi / 24
      rays.move(to: mid)
      rays.addLine(to: at(mid, a - half, 60))
      rays.addLine(to: at(mid, a + half, 60))
      rays.closeSubpath()
    }
    c.fill(rays, with: .color(amber.opacity(0.3)))
    let r = 15.5 * pop(age, 0.3)
    c.fill(disc(mid, r), with: .color(orange))
    var mark = c
    mark.translateBy(x: mid.x, y: mid.y + 0.4)
    mark.scaleBy(x: r / 15.5, y: r / 15.5)
    KoaCanvas.draw(LivePlans.mark(), in: &mark)
    let a = ease(age, 0.9, 0.6), b = ease(age, 1.1, 0.6)
    c.fill(Path(CGRect(x: 7, y: h - 9, width: 29 * a, height: 1.8)), with: .color(navy))
    c.fill(Path(CGRect(x: 7, y: h - 5.8, width: 15 * b, height: 1.8)), with: .color(orange))
  }

  private static func clock(_ c: inout GraphicsContext, _ day: String, _ t: Double) {
    fill(&c, navy)
    let mid = CGPoint(x: w / 2, y: 22), parts = Calendar.current.dateComponents([.hour, .minute, .second], from: Date(timeIntervalSinceReferenceDate: t))
    c.fill(disc(mid, 16), with: .color(cream))
    for i in 0..<12 {
      let a = Double(i) * .pi / 6
      stroke(&c, at(mid, a, i % 3 == 0 ? 11.6 : 13), at(mid, a, 14.4), navy, i % 3 == 0 ? 1.4 : 0.7)
    }
    let s = Double(parts.second ?? 0), m = Double(parts.minute ?? 0) + s / 60, hour = Double(parts.hour ?? 0) + m / 60
    // kim giây nhích từng giây, hơi nảy như đồng hồ quả lắc
    let u = t - t.rounded(.down), tick = s - 1 + min(1, u / 0.16) + 0.16 * sin(min(1, u / 0.4) * .pi * 3) * (1 - min(1, u / 0.4))
    hand(&c, mid, hour / 12, 7.6, 2, navy)
    hand(&c, mid, m / 60, 11.4, 1.4, navy)
    hand(&c, mid, tick / 60, 12.6, 0.7, orange)
    c.fill(disc(mid, 1.5), with: .color(orange))
    text(&c, day, CGPoint(x: w / 2, y: 46), 8, amber)
  }

  private static func peak(_ c: inout GraphicsContext, _ age: Double, _ t: Double) {
    let up = ease(age, 0.2, 3.4)
    c.fill(
      Path(CGRect(x: 0, y: 0, width: w, height: h)),
      with: .linearGradient(Gradient(colors: [Color(hex: "#F3B56B"), Color(hex: "#EE9152"), Color(hex: "#DD6A48")]), startPoint: .zero, endPoint: CGPoint(x: 0, y: 40)))
    let sun = CGPoint(x: 27, y: 42 - 22 * up)
    c.fill(disc(sun, 13 + 0.8 * sin(t * 1.6)), with: .color(sand.opacity(0.25)))
    c.fill(disc(sun, 9.5), with: .color(Color(hex: "#FBE9C6")))
    for (y, wide, speed) in [(11.0, 13.0, 1.6), (18, 9, 2.5)] {
      let x = (t * speed + y * 5).truncatingRemainder(dividingBy: w + 2 * wide) - wide
      c.fill(Path(roundedRect: CGRect(x: x, y: y, width: wide, height: 2.4), cornerRadius: 1.2), with: .color(sand.opacity(0.7)))
    }
    c.fill(poly([(0, 54), (0, 38), (9, 31), (21, 17), (30, 30), (43, 40), (43, 54)]), with: .color(Color(hex: "#2B3557")))
    c.fill(poly([(21, 17), (26, 24.4), (22.4, 23), (19, 26), (14.8, 24.2)]), with: .color(sand))
    stroke(&c, CGPoint(x: 21, y: 17.4), CGPoint(x: 21, y: 8), sand, 0.9)
    var flag = Path()
    flag.move(to: CGPoint(x: 21, y: 8))
    let n = 6
    func wave(_ i: Int) -> Double { 0.9 * sin(t * 6 - Double(i) * 1.1) * Double(i) / Double(n) }
    for i in 1...n { flag.addLine(to: CGPoint(x: 21 + 7.5 * Double(i) / Double(n), y: 8 + wave(i) + 1.6 * Double(i) / Double(n))) }
    for i in stride(from: n, through: 0, by: -1) { flag.addLine(to: CGPoint(x: 21 + 7.5 * Double(i) / Double(n), y: 12.6 + wave(i) - 1.6 * Double(i) / Double(n))) }
    flag.closeSubpath()
    c.fill(flag, with: .color(orange))
    var near = Path()
    near.move(to: CGPoint(x: 0, y: 46))
    near.addQuadCurve(to: CGPoint(x: w, y: 48), control: CGPoint(x: w / 2, y: 39))
    near.addLine(to: CGPoint(x: w, y: h))
    near.addLine(to: CGPoint(x: 0, y: h))
    c.fill(near, with: .color(night))
  }

  private static func week(_ c: inout GraphicsContext, _ title: String, _ done: Int, _ target: Int, _ days: [Bool], _ age: Double) {
    fill(&c, teal)
    text(&c, title, CGPoint(x: w / 2, y: 9), 6.4, amber)
    let k = pop(age, 0.4)
    var big = c
    big.translateBy(x: w / 2, y: 25)
    big.scaleBy(x: k, y: k)
    text(&big, "\(done)/\(target)", .zero, 19, cream)
    let step = 5.1, left = (w - step * Double(days.count - 1)) / 2
    for (i, on) in days.enumerated() {
      let x = left + step * Double(i), rise = ease(age, 0.9 + 0.14 * Double(i), 0.4), tall = on ? 3 + 7 * rise : 3
      c.fill(Path(roundedRect: CGRect(x: x - 1.6, y: 47 - tall, width: 3.2, height: tall), cornerRadius: 1.6), with: .color(on ? amber : cream.opacity(0.28)))
    }
  }

  private static func barbell(_ c: inout GraphicsContext, _ age: Double, _ t: Double) {
    fill(&c, orange)
    c.fill(disc(CGPoint(x: w / 2, y: 26), 19), with: .color(Color(hex: "#F0854F")))
    // đĩa vào đủ thì đòn nhún một cái
    let since = age - 2.5, dip = since > 0 ? 2.4 * exp(-2.6 * since) * sin(since * 11) : 0, y = 27 + dip
    c.fill(Path(roundedRect: CGRect(x: 2, y: y - 0.9, width: w - 4, height: 1.8), cornerRadius: 0.9), with: .color(cream))
    for (i, plate) in [(6.0, 26.0, navy), (4.6, 20, cream), (3.6, 13, amber)].enumerated() {
      let u = ease(age, 0.5 + 0.55 * Double(i), 0.5), inner = [9.4, 13.4, 17][i]
      for side in [-1.0, 1.0] {
        let x = w / 2 + side * (inner * u + 40 * (1 - u)) - side * 2.4
        c.fill(Path(roundedRect: CGRect(x: x - 1.8, y: y - plate.1 / 2, width: 3.6, height: plate.1), cornerRadius: 1.4), with: .color(plate.2))
      }
    }
    for i in 0..<3 {
      let on = ease(age, 2.6 + 0.12 * Double(i), 0.3)
      c.fill(disc(CGPoint(x: w / 2 - 5 + 5 * Double(i), y: 48), 1.3 * on), with: .color(cream))
    }
  }

  private static func pulse(_ c: inout GraphicsContext, _ t: Double) {
    fill(&c, Color(hex: "#B8402F"))
    // hai nhịp gần nhau rồi nghỉ, như tim thật
    let beat = (t * 1.1).truncatingRemainder(dividingBy: 1)
    let thump = exp(-pow((beat - 0.08) / 0.06, 2)) + 0.55 * exp(-pow((beat - 0.3) / 0.07, 2))
    let mid = CGPoint(x: w / 2, y: 20)
    c.stroke(disc(mid, 12 + 13 * beat), with: .color(sand.opacity(0.4 * (1 - beat))), lineWidth: 1)
    var heart = c
    heart.translateBy(x: mid.x, y: mid.y)
    heart.scaleBy(x: 1 + 0.13 * thump, y: 1 + 0.13 * thump)
    var p = Path()
    p.move(to: CGPoint(x: 0, y: 11))
    p.addCurve(to: CGPoint(x: 0, y: -5), control1: CGPoint(x: -19, y: -1), control2: CGPoint(x: -9, y: -16))
    p.addCurve(to: CGPoint(x: 0, y: 11), control1: CGPoint(x: 9, y: -16), control2: CGPoint(x: 19, y: -1))
    heart.fill(p, with: .color(sand))
    var line = Path()
    for i in 0...86 {
      let x = Double(i) / 2, u = (x / 22 - t * 1.1).truncatingRemainder(dividingBy: 1), v = u < 0 ? u + 1 : u
      let y = 44 - 8 * exp(-pow((v - 0.5) / 0.028, 2)) + 3 * exp(-pow((v - 0.57) / 0.03, 2)) - 1.8 * exp(-pow((v - 0.78) / 0.06, 2))
      if i == 0 { line.move(to: CGPoint(x: x, y: y)) } else { line.addLine(to: CGPoint(x: x, y: y)) }
    }
    c.stroke(line, with: .color(amber), style: StrokeStyle(lineWidth: 1.4, lineCap: .round, lineJoin: .round))
  }

  private static func record(_ c: inout GraphicsContext, _ title: String, _ value: String, _ name: String, _ age: Double) {
    fill(&c, amber)
    for i in 0..<5 {
      let tall = (6 + 5.5 * Double(i)) * ease(age, 0.3 + 0.13 * Double(i), 0.6)
      c.fill(Path(CGRect(x: 2 + 8 * Double(i), y: h - tall, width: 7, height: tall)), with: .color(i == 4 ? orange : Color(hex: "#C9852B")))
    }
    text(&c, title, CGPoint(x: w / 2, y: 8), 6.4, navy)
    let k = pop(age, 1)
    var big = c
    big.translateBy(x: w / 2, y: 21)
    big.scaleBy(x: k, y: k)
    text(&big, value, .zero, 14, navy)
    text(&c, name, CGPoint(x: w / 2, y: 48), 5.6, sand)
  }

  private static func weather(_ c: inout GraphicsContext, _ kind: KoaWeather, _ word: String, _ t: Double) {
    let wet = kind == .rain || kind == .fog
    fill(&c, wet ? Color(hex: "#4F6B80") : kind == .snow ? Color(hex: "#5C86A8") : Color(hex: "#3F86A8"))
    let mid = CGPoint(x: w / 2, y: 21)
    if kind == .clear || kind == .cloudy {
      let sun = kind == .clear ? mid : CGPoint(x: 28, y: 15), r = kind == .clear ? 8.0 : 6
      for i in 0..<10 {
        let a = Double(i) * .pi / 5 + t * 0.35, long = 3 + 0.9 * sin(t * 2.2 + Double(i) * .pi)
        stroke(&c, at(sun, a, r + 2.4), at(sun, a, r + 2.4 + long), amber, 1.6)
      }
      c.fill(disc(sun, r), with: .color(Color(hex: "#F6C25A")))
    }
    if kind == .rain || kind == .snow {
      for i in 0..<7 {
        let s = Double(i), fall = (t * (kind == .rain ? 1.5 : 0.35) + s * 0.37).truncatingRemainder(dividingBy: 1), y = 24 + 15 * fall
        let x = 10 + 4 * s + (kind == .snow ? 1.4 * sin(t * 1.3 + s) : -2 * fall), a = sin(fall * .pi)
        if kind == .rain {
          stroke(&c, CGPoint(x: x, y: y), CGPoint(x: x - 0.7, y: y + 3.4), sand.opacity(a), 1)
        } else {
          c.fill(disc(CGPoint(x: x, y: y), 1.2), with: .color(sand.opacity(a)))
        }
      }
    }
    if kind != .clear {
      let x = mid.x - 1 + 1.2 * sin(t * 0.7), y = kind == .cloudy ? 24.0 : 18
      var cloud = Path(roundedRect: CGRect(x: x - 13, y: y - 2, width: 26, height: 8), cornerRadius: 4)
      cloud.addPath(disc(CGPoint(x: x - 5, y: y - 2.4), 5.4))
      cloud.addPath(disc(CGPoint(x: x + 4, y: y - 4), 7))
      c.fill(cloud, with: .color(sand))
    }
    if kind == .fog {
      for i in 0..<3 {
        let s = Double(i), x = 4 * sin(t * 0.6 + s * 2)
        c.fill(Path(roundedRect: CGRect(x: 7 + x, y: 28 + 4 * s, width: 28, height: 1.8), cornerRadius: 0.9), with: .color(sand.opacity(0.8 - 0.2 * s)))
      }
    }
    text(&c, word, CGPoint(x: w / 2, y: 47), 7, sand)
  }

  private static func words(_ c: inout GraphicsContext, _ words: [String], _ age: Double) {
    for (i, word) in words.prefix(3).enumerated() {
      let s = Double(i), band = CGRect(x: 0, y: 18 * s, width: w, height: 18.1), side = i % 2 == 0 ? -1.0 : 1.0
      c.fill(Path(band), with: .color([navy, orange, teal][i]))
      let u = ease(age, 0.3 + 0.45 * s, 0.55)
      text(&c, word, CGPoint(x: w / 2 + side * 50 * (1 - u), y: 18 * s + 9), 13, [cream, sand, amber][i])
    }
  }

  // MARK: - Đồ nghề

  private static func smooth(_ u: Double) -> Double { let v = min(1, max(0, u)); return v * v * (3 - 2 * v) }
  /// Vào nhanh rồi êm dần.
  private static func ease(_ age: Double, _ from: Double, _ long: Double) -> Double { 1 - pow(1 - min(1, max(0, (age - from) / long)), 3) }
  /// Bật ra, quá đà một chút rồi về đúng cỡ.
  private static func pop(_ age: Double, _ from: Double) -> Double {
    let u = age - from
    return u <= 0 ? 0 : max(0, 1 - exp(-6 * u) * cos(9 * u))
  }
  private static func fill(_ c: inout GraphicsContext, _ tone: Color) { c.fill(Path(CGRect(x: -1, y: -1, width: w + 2, height: h + 2)), with: .color(tone)) }
  private static func disc(_ p: CGPoint, _ r: Double) -> Path { Path(ellipseIn: CGRect(x: p.x - r, y: p.y - r, width: 2 * r, height: 2 * r)) }
  private static func at(_ p: CGPoint, _ a: Double, _ r: Double) -> CGPoint { CGPoint(x: p.x + sin(a) * r, y: p.y - cos(a) * r) }
  private static func hand(_ c: inout GraphicsContext, _ mid: CGPoint, _ turn: Double, _ long: Double, _ wide: Double, _ tone: Color) {
    stroke(&c, mid, at(mid, turn * 2 * .pi, long), tone, wide)
  }
  private static func stroke(_ c: inout GraphicsContext, _ a: CGPoint, _ b: CGPoint, _ tone: Color, _ wide: Double) {
    c.stroke(Path { $0.move(to: a); $0.addLine(to: b) }, with: .color(tone), style: StrokeStyle(lineWidth: wide, lineCap: .round))
  }
  private static func poly(_ pts: [(Double, Double)]) -> Path {
    Path { p in p.addLines(pts.map { CGPoint(x: $0.0, y: $0.1) }); p.closeSubpath() }
  }
  /// Chữ in trên áp phích, co lại cho vừa khung. Cỡ theo tranh, không theo cỡ chữ của máy.
  private static func text(_ c: inout GraphicsContext, _ s: String, _ at: CGPoint, _ size: Double, _ tone: Color) {
    let r = c.resolve(Text(verbatim: s).font(.system(size: size, weight: .heavy, design: .rounded)).foregroundStyle(tone))
    let wide = r.measure(in: CGSize(width: 400, height: 100)).width, k = min(1, (w - 5) / max(1, wide))
    var one = c
    one.translateBy(x: at.x, y: at.y)
    one.scaleBy(x: k, y: k)
    one.draw(r, at: .zero, anchor: .center)
  }
}
