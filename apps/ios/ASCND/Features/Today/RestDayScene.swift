import ASCNDCore
import SwiftUI

/// Cảnh của thẻ tập trong ngày nghỉ (22/12, đề xuất 5.1). Trước đây ngày nghỉ vẫn vẽ Koa nâng tạ.
///
/// Koa ở đây là Koa của người dùng (đồ đang mặc, đúng vóc), quấn chăn giữa góc cây lá trong nắng chiều.
/// Đứng yên: thẻ là chỗ liếc qua, không phải cảnh diễn.
struct RestDayScene: View {
  private static let sky = [Color(red: 0.13, green: 0.36, blue: 0.40), Color(red: 0.30, green: 0.58, blue: 0.54)]
  private static let glow = Color(red: 1.0, green: 0.86, blue: 0.60)
  private static let leaf = [Color(red: 0.32, green: 0.62, blue: 0.46), Color(red: 0.07, green: 0.28, blue: 0.29)]
  private static let blanket = [Color(red: 0.97, green: 0.78, blue: 0.60), Color(red: 0.80, green: 0.50, blue: 0.42)]
  private static let cuff = Color(red: 1.0, green: 0.93, blue: 0.84)

  var body: some View {
    GeometryReader { geo in
      let w = geo.size.width, h = geo.size.height
      ZStack {
        LinearGradient(colors: Self.sky, startPoint: .top, endPoint: .bottom)
        RadialGradient(
          colors: [Self.glow, Self.glow.opacity(0)], center: .init(x: 0.78, y: 0.12), startRadius: 0, endRadius: w * 0.7)
        // Lá xa mờ, lá gần rõ: có chiều sâu như bốn thẻ vẽ tay bên cạnh.
        plant(w * 0.8).blur(radius: w * 0.012).opacity(0.55).position(x: w * 0.27, y: h * 0.42)
        plant(w * 0.8).blur(radius: w * 0.012).opacity(0.55).position(x: w * 0.74, y: h * 0.4)
        plant(w).position(x: w * 0.07, y: h * 0.62)
        plant(w).position(x: w * 0.95, y: h * 0.66)
        MascotFigureView(emotion: .recover, wearsOwn: true, size: w * 0.5, animated: false)
          .position(x: w * 0.5, y: h * 0.6)
        blanket(w, h)
      }
    }
    .accessibilityHidden(true)
  }

  private func plant(_ w: CGFloat) -> some View {
    ZStack {
      ForEach([-2, 2, -1, 1, 0], id: \.self) { i in
        LeafShape()
          .fill(LinearGradient(colors: Self.leaf, startPoint: .top, endPoint: .bottom))
          .overlay { LeafShape().stroke(Self.glow.opacity(0.22), lineWidth: w * 0.003) }
          .frame(width: w * 0.085, height: w * (0.32 - 0.03 * abs(Double(i))))
          .offset(y: -w * 0.15)
          .rotationEffect(.degrees(Double(i) * 27))
      }
    }
    .offset(y: w * 0.14)
  }

  /// Chăn quấn quanh Koa: mép trên lật ra màu sáng, vài nếp toả từ giữa.
  private func blanket(_ w: CGFloat, _ h: CGFloat) -> some View {
    let top = BlanketShape()
    return ZStack {
      top.fill(LinearGradient(colors: Self.blanket, startPoint: .top, endPoint: .bottom))
        .shadow(color: .black.opacity(0.28), radius: w * 0.02, y: -w * 0.004)
      ForEach([0.16, 0.36, 0.64, 0.84], id: \.self) { x in
        Path { p in
          p.move(to: CGPoint(x: w * (0.5 + (x - 0.5) * 0.7), y: h * (0.8 + abs(x - 0.5) * 0.12)))
          p.addQuadCurve(to: CGPoint(x: w * (0.5 + (x - 0.5) * 1.3), y: h * 1.02),
                         control: CGPoint(x: w * (0.5 + (x - 0.5) * 0.8), y: h * 0.94))
        }
        .stroke(Color.black.opacity(0.10), style: StrokeStyle(lineWidth: w * 0.012, lineCap: .round))
      }
      top.stroke(Self.cuff, style: StrokeStyle(lineWidth: w * 0.045, lineCap: .round))
    }
  }

  private struct LeafShape: Shape {
    func path(in r: CGRect) -> Path {
      var p = Path()
      p.move(to: CGPoint(x: r.midX, y: r.minY))
      p.addQuadCurve(to: CGPoint(x: r.midX, y: r.maxY), control: CGPoint(x: r.maxX + r.width * 0.35, y: r.height * 0.45))
      p.addQuadCurve(to: CGPoint(x: r.midX, y: r.minY), control: CGPoint(x: r.minX - r.width * 0.35, y: r.height * 0.45))
      return p
    }
  }

  private struct BlanketShape: Shape {
    func path(in r: CGRect) -> Path {
      var p = Path()
      let edge = r.width * 0.06
      p.move(to: CGPoint(x: -edge, y: r.height * 1.08))
      p.addCurve(
        to: CGPoint(x: r.midX, y: r.height * 0.77),
        control1: CGPoint(x: r.width * 0.10, y: r.height * 0.80), control2: CGPoint(x: r.width * 0.30, y: r.height * 0.70))
      p.addCurve(
        to: CGPoint(x: r.width + edge, y: r.height * 1.08),
        control1: CGPoint(x: r.width * 0.70, y: r.height * 0.70), control2: CGPoint(x: r.width * 0.90, y: r.height * 0.80))
      return p
    }
  }
}

#if DEBUG
  #Preview("Ngày nghỉ") {
    RestDayScene().aspectRatio(638 / 384, contentMode: .fit).clipShape(.rect(cornerRadius: 24)).padding()
  }
#endif
