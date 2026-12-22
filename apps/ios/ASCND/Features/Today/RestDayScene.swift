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
  private static let blanket = [Color(red: 0.93, green: 0.68, blue: 0.30), Color(red: 0.72, green: 0.44, blue: 0.16)]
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
      ForEach([-2, 2, -1, 1, 0] as [CGFloat], id: \.self) { i in
        let tall: CGFloat = 0.32 - 0.03 * abs(i)
        LeafShape()
          .fill(LinearGradient(colors: Self.leaf, startPoint: .top, endPoint: .bottom))
          .overlay { LeafShape().stroke(Self.glow.opacity(0.22), lineWidth: w * 0.003) }
          .frame(width: w * 0.085, height: w * tall)
          .offset(y: -w * 0.15)
          .rotationEffect(.degrees(Double(i * 27)))
      }
    }
    .offset(y: w * 0.14)
  }

  /// Chăn len Koa kéo lên tới ngực: một mép cong liền, gấp mí sáng, vài sọc chạy theo mép, hai tay giữ mí.
  private func blanket(_ w: CGFloat, _ h: CGFloat) -> some View {
    ZStack {
      Drape(top: 0.76).fill(LinearGradient(colors: Self.blanket, startPoint: .center, endPoint: .bottom))
        .shadow(color: .black.opacity(0.3), radius: w * 0.02, y: -w * 0.004)
      ForEach([0.93, 1.0] as [CGFloat], id: \.self) { y in
        Drape(top: y).stroke(Self.cuff.opacity(0.45), lineWidth: w * 0.012)
      }
      Drape(top: 0.79).stroke(Self.cuff, lineWidth: w * 0.055)
      Drape(top: 0.835).stroke(Color.black.opacity(0.12), lineWidth: w * 0.004)
      paw(x: w * 0.33, w, h)
      paw(x: w * 0.67, w, h)
    }
  }

  private func paw(x: CGFloat, _ w: CGFloat, _ h: CGFloat) -> some View {
    KoaPaw().frame(width: w * 0.105, height: w * 0.075).position(x: x, y: h * 0.80)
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

  /// Mặt chăn; `top` = độ cao của mép trên ở giữa thẻ, hai bên thoải xuống.
  private struct Drape: Shape {
    let top: CGFloat
    func path(in r: CGRect) -> Path {
      var p = Path()
      let edge = r.width * 0.08, side = r.height * (top + 0.10)
      p.move(to: CGPoint(x: -edge, y: r.height * 1.3))
      p.addLine(to: CGPoint(x: -edge, y: side))
      p.addQuadCurve(to: CGPoint(x: r.width + edge, y: side), control: CGPoint(x: r.midX, y: r.height * (top - 0.10)))
      p.addLine(to: CGPoint(x: r.width + edge, y: r.height * 1.3))
      p.closeSubpath()
      return p
    }
  }
}

#if DEBUG
  #Preview("Ngày nghỉ") {
    RestDayScene().aspectRatio(638 / 384, contentMode: .fit).clipShape(.rect(cornerRadius: 24)).padding()
  }
#endif
