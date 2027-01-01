import ASCNDDesignSystem
import SwiftUI

/// The picture on a goal card, drawn only for onboarding: each one says what the goal does to you.
///
/// Hình của thẻ mục tiêu, vẽ riêng cho màn làm quen (Kiệt 01/01/2027: không mượn hình của chỗ khác). Lên cơ: cột cao dần;
/// giảm mỡ: đường cân nặng đi xuống; khoẻ hơn: đòn thêm bánh tạ; giữ dáng: đường đi trong một khoảng. Chọn thì hình tự vẽ lại.
struct GoalMark: View {
  let goal: String
  let selected: Bool
  @Environment(\.accessibilityReduceMotion) private var reduceMotion
  @State private var drawn: Double = 1

  var body: some View {
    GoalDrawing(goal: goal, drawn: drawn, ink: selected ? WorkoutsHomeView.accent : DS.Color.foreground.swiftUI)
      .frame(height: 76)
      .accessibilityHidden(true)
      .onChange(of: selected) { _, on in
        guard on, !reduceMotion else { return }
        drawn = 0
        withAnimation(.easeOut(duration: 0.7)) { drawn = 1 }
      }
  }
}

private struct GoalDrawing: View, @preconcurrency Animatable {
  let goal: String
  var drawn: Double
  let ink: Color

  var animatableData: Double {
    get { drawn }
    set { drawn = newValue }
  }

  var body: some View {
    let faint = DS.Color.ringTrack.swiftUI
    Canvas { c, s in
      switch goal {
      case "bulk": bars(c, s, faint)
      case "cut": trend(c, s, faint)
      case "strength": barbell(c, s, faint)
      default: steady(c, s, faint)
      }
    }
  }

  private func part(_ i: Int, of n: Int) -> Double {
    min(max(drawn * Double(n) - Double(i), 0), 1)
  }

  private func bars(_ c: GraphicsContext, _ s: CGSize, _ faint: Color) {
    let n = 5, gap = 8.0, w = (s.width - gap * Double(n - 1)) / Double(n)
    for i in 0..<n {
      let full = s.height * (0.28 + 0.18 * Double(i)), h = max(12, full * part(i, of: n))
      let r = CGRect(x: Double(i) * (w + gap), y: s.height - h, width: w, height: h)
      c.fill(Path(roundedRect: r, cornerRadius: 6), with: .color(i == n - 1 ? ink : faint))
    }
  }

  private func line(_ s: CGSize, _ y: (Double) -> Double) -> (Path, CGPoint) {
    let from = 4.0, to = s.width - 8, end = from + (to - from) * max(drawn, 0.02)
    var p = Path()
    p.move(to: CGPoint(x: from, y: y(0)))
    for x in stride(from: from + 1, through: end, by: 1) { p.addLine(to: CGPoint(x: x, y: y((x - from) / (to - from)))) }
    return (p, CGPoint(x: end, y: y((end - from) / (to - from))))
  }

  private func dot(_ c: GraphicsContext, _ p: CGPoint) {
    c.fill(Path(ellipseIn: CGRect(x: p.x - 7, y: p.y - 7, width: 14, height: 14)), with: .color(ink))
  }

  private func trend(_ c: GraphicsContext, _ s: CGSize, _ faint: Color) {
    let (p, end) = line(s) { u in 10 + (s.height - 20) * (u * u * (3 - 2 * u)) + sin(u * 15) * 3.5 * (1 - u) }
    var goal = Path()
    goal.move(to: CGPoint(x: 0, y: s.height - 10))
    goal.addLine(to: CGPoint(x: s.width, y: s.height - 10))
    c.stroke(goal, with: .color(faint), style: StrokeStyle(lineWidth: 2, lineCap: .round, dash: [2, 7]))
    c.stroke(p, with: .color(ink), style: StrokeStyle(lineWidth: 5, lineCap: .round, lineJoin: .round))
    dot(c, end)
  }

  private func steady(_ c: GraphicsContext, _ s: CGSize, _ faint: Color) {
    let band = CGRect(x: 0, y: s.height * 0.26, width: s.width, height: s.height * 0.48)
    c.fill(Path(roundedRect: band, cornerRadius: 10), with: .color(faint.opacity(0.45)))
    let (p, end) = line(s) { u in s.height / 2 + sin(u * 12) * s.height * 0.1 }
    c.stroke(p, with: .color(ink), style: StrokeStyle(lineWidth: 5, lineCap: .round, lineJoin: .round))
    dot(c, end)
  }

  /// Nhìn thẳng: hai bánh có sẵn, bánh lớn màu nhấn lắp vào ngoài cùng.
  private func barbell(_ c: GraphicsContext, _ s: CGSize, _ faint: Color) {
    let y = s.height / 2, mid = s.width / 2
    func box(_ x: Double, _ w: Double, _ h: Double, _ color: Color) {
      for side in [-1.0, 1.0] {
        c.fill(Path(roundedRect: CGRect(x: mid + side * x - w / 2, y: y - h / 2, width: w, height: h), cornerRadius: 5), with: .color(color))
      }
    }
    c.fill(Path(roundedRect: CGRect(x: 0, y: y - 3, width: s.width, height: 6), cornerRadius: 3), with: .color(faint))
    let inner = s.width * 0.21, slide = (1 - drawn) * s.width * 0.16
    box(inner, 13, s.height * 0.94, faint)
    box(inner + 17, 13, s.height * 0.74, faint)
    box(inner + 34 + slide, 13, s.height * 0.56, ink.opacity(0.2 + 0.8 * drawn))
  }
}
