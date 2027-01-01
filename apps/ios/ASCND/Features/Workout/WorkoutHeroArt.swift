import ASCNDDesignSystem
import SwiftUI

/// The 3D athlete on today's workout card, fading into the card at the bottom.
///
/// Hình dựng từ Motion Kit của ASCND (`artifacts/exercise-visual-system/stills`), nền trong, mỗi hình một bản sáng một bản tối.
struct WorkoutHeroArt: View {
  let image: String
  let height: CGFloat

  var body: some View {
    Image(image)
      .resizable()
      .scaledToFit()
      .frame(maxWidth: .infinity)
      .frame(height: height)
      .mask {
        LinearGradient(
          stops: [.init(color: .black, location: 0), .init(color: .black, location: 0.8), .init(color: .clear, location: 1)],
          startPoint: .top, endPoint: .bottom)
      }
      // hình khổ ngang (đẩy ngực): giá tạ ra khỏi khung thì tan dần, không đứt thẳng
      .mask {
        LinearGradient(
          stops: [
            .init(color: .clear, location: 0), .init(color: .black, location: 0.1), .init(color: .black, location: 0.9),
            .init(color: .clear, location: 1),
          ], startPoint: .leading, endPoint: .trailing)
      }
      .accessibilityHidden(true)
  }
}

extension View {
  /// Mặt thẻ "studio" (Kiệt 27/12: "kiểu thẻ cũng nên thay đổi cho sang hơn"): nền chuyển sắc như phông chụp ảnh,
  /// một nét sáng ở mép trên thay cho viền quanh thẻ.
  func studioCard(radius: CGFloat = 32, glow: Bool = true) -> some View { modifier(StudioCardSurface(radius: radius, glow: glow)) }
}

private struct StudioCardSurface: ViewModifier {
  let radius: CGFloat
  /// Tắt khi thẻ đã có đèn riêng (màn đang tập: đèn rọi từ góc).
  let glow: Bool
  @Environment(\.colorScheme) private var scheme

  func body(content: Content) -> some View {
    let shape = RoundedRectangle(cornerRadius: radius, style: .continuous)
    let dark = scheme == .dark
    content
      .background {
        ZStack {
          LinearGradient(
            colors: dark
              ? [Color(red: 0.135, green: 0.125, blue: 0.12), Color(red: 0.045, green: 0.042, blue: 0.04)]
              : [.white, Color(red: 0.925, green: 0.91, blue: 0.89)],
            startPoint: .top, endPoint: .bottom)
          // quầng sáng sau lưng người tập
          RadialGradient(
            colors: [dark ? Color(red: 0.36, green: 0.31, blue: 0.28).opacity(0.6) : .white, .clear],
            center: .init(x: 0.5, y: 0.48), startRadius: 0, endRadius: 210)
            .opacity(glow ? 1 : 0)
        }
      }
      .clipShape(shape)
      .background { DSOuterShadow(shape: shape, color: .black.opacity(dark ? 0.45 : 0.1), radius: 26, y: 14) }
      .overlay {
        shape.strokeBorder(
          LinearGradient(colors: [.white.opacity(dark ? 0.2 : 0.9), .clear], startPoint: .top, endPoint: .center), lineWidth: 0.75)
      }
  }
}
