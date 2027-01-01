import ASCNDDesignSystem
import SwiftUI

/// The moving picture behind a permission page, drawn in code: it shows what the permission gives you.
///
/// Hình phẳng tràn màn hình (Kiệt 01/01/2027: không cần 3D). Mỗi cảnh là một hàm của thời gian nên giảm chuyển động thì
/// đứng yên ở khung nói rõ nhất. Số trong hình là ví dụ.
struct PermissionScene: View {
  let ask: PermissionAsk
  @Environment(\.accessibilityReduceMotion) private var reduceMotion
  @State private var start = Date.now

  var body: some View {
    TimelineView(.animation(paused: reduceMotion)) { clock in
      let t = reduceMotion ? still : clock.date.timeIntervalSince(start)
      GeometryReader { g in
        switch ask {
        case .health: HeartScene(t: t, size: g.size)
        case .motion: StepScene(t: t, size: g.size)
        case .notifications: RestScene(t: t, size: g.size)
        case .camera: ScanScene(t: t, size: g.size)
        }
      }
    }
    .foregroundStyle(.white)
    .environment(\.dynamicTypeSize, .large)
    .accessibilityHidden(true)
  }

  private var still: Double {
    switch ask {
    case .health: 1.9
    case .motion: 2.6
    case .notifications: 4.6
    case .camera: 2.6
    }
  }

  static let ember = Color(red: 1, green: 0.42, blue: 0.15)

  /// 0 → 1 trong khoảng [a, b], vào ra êm.
  static func ease(_ t: Double, _ a: Double, _ b: Double) -> Double {
    let u = min(max((t - a) / (b - a), 0), 1)
    return u * u * (3 - 2 * u)
  }
}

/// Đường nhịp tim chạy ngang cả màn, con số nhảy theo từng nhịp.
private struct HeartScene: View {
  let t: Double
  let size: CGSize
  private let beat = 0.95

  /// Hình một nhịp, `x` tính bằng giây kể từ đầu nhịp.
  private nonisolated func wave(_ x: Double) -> Double {
    func bump(_ at: Double, _ w: Double, _ h: Double) -> Double { h * exp(-pow((x - at) / w, 2)) }
    return bump(0.18, 0.035, 0.10) + bump(0.325, 0.012, -0.14) + bump(0.36, 0.016, 1) + bump(0.40, 0.015, -0.36) + bump(0.60, 0.05, 0.20)
  }

  var body: some View {
    let phase = t.truncatingRemainder(dividingBy: beat)
    let kick = exp(-max(phase - 0.36, 0) * 7) * (phase > 0.34 ? 1 : 0)
    ZStack {
      Canvas { c, s in
        let mid = s.height * 0.43
        let head = s.width * 0.80
        let speed = s.width / 2.1
        func y(_ x: Double) -> Double {
          let time = t - (head - x) / speed
          let u = time.truncatingRemainder(dividingBy: beat)
          return mid - wave(u < 0 ? u + beat : u) * s.height * 0.135
        }
        // Một nét liền, mờ dần về bên trái.
        var line = Path()
        line.move(to: CGPoint(x: 0, y: y(0)))
        for x in stride(from: 1.0, through: head, by: 1) { line.addLine(to: CGPoint(x: x, y: y(x))) }
        c.stroke(
          line,
          with: .linearGradient(
            Gradient(colors: [PermissionScene.ember.opacity(0), PermissionScene.ember.opacity(0.35), PermissionScene.ember]),
            startPoint: .zero, endPoint: CGPoint(x: head, y: 0)),
          style: StrokeStyle(lineWidth: 5, lineCap: .round, lineJoin: .round))
        let dot = CGPoint(x: head, y: y(head))
        c.drawLayer { l in
          l.addFilter(.blur(radius: 16))
          l.fill(Path(ellipseIn: CGRect(x: dot.x - 18, y: dot.y - 18, width: 36, height: 36)), with: .color(PermissionScene.ember.opacity(0.9)))
        }
        c.fill(Path(ellipseIn: CGRect(x: dot.x - 7, y: dot.y - 7, width: 14, height: 14)), with: .color(.white))
      }
      HStack(alignment: .center, spacing: 14) {
        Image(systemName: "heart.fill")
          .font(.system(size: 40, weight: .bold))
          .foregroundStyle(PermissionScene.ember)
          .scaleEffect(1 + 0.18 * kick)
        Text(verbatim: "62")
          .font(.system(size: 104, weight: .bold, design: .rounded).monospacedDigit())
          .tracking(-3)
      }
      .position(x: size.width / 2, y: size.height * 0.20)
    }
  }
}

/// Vòng vạch sáng dần theo số bước đếm lên.
private struct StepScene: View {
  let t: Double
  let size: CGSize

  var body: some View {
    let u = t.truncatingRemainder(dividingBy: 6)
    let done = 1 - pow(1 - min(u / 2.6, 1), 3)
    let gone = PermissionScene.ease(u, 5.5, 6)
    let steps = Int(8204 * done)
    ZStack {
      Canvas { c, s in
        let mid = CGPoint(x: s.width / 2, y: s.height * 0.34)
        let r = s.width * 0.40
        let count = 72
        for i in 0..<count {
          let f = Double(i) / Double(count)
          let on = f < done * 0.82
          let near = max(0, 1 - abs(f - done * 0.82) * 14) * (done < 1 ? 1 : 0)
          let a = f * 2 * .pi - .pi / 2
          let long = 26 + 16 * near
          var p = Path()
          p.move(to: CGPoint(x: mid.x + cos(a) * (r - long), y: mid.y + sin(a) * (r - long)))
          p.addLine(to: CGPoint(x: mid.x + cos(a) * r, y: mid.y + sin(a) * r))
          c.stroke(p, with: .color(on ? PermissionScene.ember : .white.opacity(0.14)), style: StrokeStyle(lineWidth: 5, lineCap: .round))
        }
      }
      VStack(spacing: 2) {
        Image(systemName: "figure.walk").font(.system(size: 34, weight: .semibold)).foregroundStyle(PermissionScene.ember)
        Text(steps, format: .number)
          .font(.system(size: 66, weight: .bold, design: .rounded).monospacedDigit())
          .tracking(-2)
      }
      .position(x: size.width / 2, y: size.height * 0.34)
    }
    .opacity(1 - gone)
  }
}

/// Đồng hồ nghỉ về 0, rồi thông báo rơi xuống như trên máy thật.
private struct RestScene: View {
  let t: Double
  let size: CGSize

  var body: some View {
    let u = t.truncatingRemainder(dividingBy: 7)
    let left = max(0, 1 - u / 3.6)
    let down = spring(u - 3.7) * (1 - PermissionScene.ease(u, 6.4, 6.8))
    let wave = min(max((u - 3.6) / 1.1, 0), 1)
    let r = size.width * 0.36
    // Viết rõ kiểu: Xcode trên máy kiểm tra không tự chọn được phép cộng CGFloat / Double.
    let top: CGFloat = -60
    let bannerY: CGFloat = top + (size.height * 0.135 - top) * CGFloat(down)
    ZStack {
      ZStack {
        Circle().stroke(.white.opacity(0.12), lineWidth: 14)
        Circle()
          .trim(from: 0, to: left)
          .stroke(PermissionScene.ember, style: StrokeStyle(lineWidth: 14, lineCap: .round))
          .rotationEffect(.degrees(-90))
          .opacity(left > 0 ? 1 : 0)
        Circle()
          .stroke(PermissionScene.ember.opacity(wave > 0 ? 1 - wave : 0), lineWidth: 14 * (1 - wave) + 1)
          .scaleEffect(1 + 0.5 * wave)
        Text(verbatim: "0:0\(Int((left * 3.6).rounded(.up)))")
          .font(.system(size: 84, weight: .bold, design: .rounded).monospacedDigit())
          .tracking(-2)
      }
      .frame(width: r * 2, height: r * 2)
      .position(x: size.width / 2, y: size.height * 0.38)
      banner
        .position(x: size.width / 2, y: bannerY)
    }
  }

  /// Rơi xuống, quá một chút rồi về chỗ.
  private func spring(_ x: Double) -> Double { x <= 0 ? 0 : 1 - exp(-7 * x) * cos(9 * x) }

  private var banner: some View {
    HStack(spacing: 12) {
      Image("BrandMark")
        .resizable()
        .scaledToFit()
        .padding(8)
        .frame(width: 42, height: 42)
        .background(.black, in: .rect(cornerRadius: 10, style: .continuous))
      VStack(alignment: .leading, spacing: 1) {
        Text("rest.over.title").font(.system(size: 16, weight: .semibold))
        Text("rest.over.body").font(.system(size: 15)).opacity(0.75)
      }
      Spacer(minLength: 0)
    }
    .padding(14)
    .frame(width: size.width - 28)
    .background(Color(white: 0.17), in: .rect(cornerRadius: 26, style: .continuous))
  }
}

/// Khung ngắm siết vào mã vạch, tia quét đi qua, món ăn hiện ra.
private struct ScanScene: View {
  let t: Double
  let size: CGSize
  private static let bars: [CGFloat] = [3, 1, 2, 4, 1, 1, 3, 2, 1, 4, 2, 1, 1, 3, 1, 2, 4, 1, 3, 1, 2, 2, 1, 4, 1, 3, 1, 1, 2, 3, 4, 1, 2]

  var body: some View {
    let u = t.truncatingRemainder(dividingBy: 6)
    let lock = PermissionScene.ease(u, 0.1, 0.7)
    let scan = PermissionScene.ease(u, 0.8, 1.9)
    let found = PermissionScene.ease(u, 1.95, 2.35) * (1 - PermissionScene.ease(u, 5.5, 5.9))
    let gone = PermissionScene.ease(u, 5.5, 5.9)
    let w = size.width * (0.86 - 0.08 * lock)
    let h = w * 0.78
    ZStack {
      ZStack {
        Canvas { c, s in
          let unit = s.width / Self.bars.reduce(0, +)
          var x: CGFloat = 0
          for (i, b) in Self.bars.enumerated() {
            if i.isMultiple(of: 2) {
              let passed = x / s.width < scan
              c.fill(Path(CGRect(x: x, y: 0, width: b * unit, height: s.height)), with: .color(passed ? PermissionScene.ember : .white))
            }
            x += b * unit
          }
        }
        .frame(width: w * 0.74, height: h * 0.56)
        Capsule().fill(.white).frame(width: 4, height: h * 0.72)
          .shadow(color: PermissionScene.ember, radius: 14)
          .offset(x: w * 0.74 * (scan - 0.5))
          .opacity(scan > 0 && scan < 1 ? 1 : 0)
        Corners(length: 44, radius: 26).stroke(found > 0.5 ? PermissionScene.ember : .white, style: StrokeStyle(lineWidth: 6, lineCap: .round)).frame(width: w, height: h)
      }
      .position(x: size.width / 2, y: size.height * 0.30)
      HStack(spacing: 10) {
        Image(systemName: "checkmark.circle.fill").foregroundStyle(PermissionScene.ember)
        Text("permission.camera.sample")
        Text(verbatim: "97 \(String(localized: "ar.unit.kcal"))").opacity(0.6)
      }
      .font(.system(size: 18, weight: .semibold))
      .padding(.horizontal, 20)
      .frame(height: 54)
      .background(Color(white: 0.17), in: .capsule)
      .scaleEffect(0.86 + 0.14 * found)
      .opacity(found)
      .position(x: size.width / 2, y: size.height * 0.30 + h / 2 + 50)
    }
    .opacity(1 - gone)
  }

  /// Bốn góc của khung ngắm.
  private struct Corners: Shape {
    let length: CGFloat
    let radius: CGFloat
    func path(in r: CGRect) -> Path {
      var p = Path()
      for (x, dx) in [(r.minX, 1.0), (r.maxX, -1.0)] {
        for (y, dy) in [(r.minY, 1.0), (r.maxY, -1.0)] {
          p.move(to: CGPoint(x: x, y: y + dy * length))
          p.addLine(to: CGPoint(x: x, y: y + dy * radius))
          p.addQuadCurve(to: CGPoint(x: x + dx * radius, y: y), control: CGPoint(x: x, y: y))
          p.addLine(to: CGPoint(x: x + dx * length, y: y))
        }
      }
      return p
    }
  }
}
