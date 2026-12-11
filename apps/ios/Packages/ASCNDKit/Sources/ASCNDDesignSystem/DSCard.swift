// Thẻ của ASCND — C sở hữu (#229, #247).
//
// Vùng chứa nội dung: mặt kính, viền sáng mảnh và bo góc theo token.
#if canImport(SwiftUI)
public import SwiftUI

public struct DSCard<Content: View>: View {
  let content: Content
  @Environment(\.accessibilityReduceTransparency) private var reduceTransparency
  @Environment(\.colorScheme) private var scheme

  public init(@ViewBuilder content: () -> Content) {
    self.content = content()
  }

  /// Kính của hệ thống trên nền giấy (chủ dự án, 2026-10-12 — cùng chất liệu
  /// với các thẻ của Hôm nay): iOS 26 `glassEffect`, máy cũ hơn material;
  /// viền sáng mảnh ở mép trên, bóng mềm có độ lệch. Reduce Transparency →
  /// mặt thẻ đặc với viền token như trước.
  public var body: some View {
    content
      .padding(DS.Spacing.card)
      .dsCard()
  }
}

extension View {
  /// MẶT THẺ DUY NHẤT của app (15/10, audit toàn app — chủ dự án: "kính iOS 26
  /// nhưng vẫn có fallback cho máy cũ"). Thay `todayCard`, `DSCard`,
  /// `AssistantSurface`, `NewsCardSurface` và các mặt trắng tự vẽ:
  /// - iOS 26: kính hệ thống (`glassEffect`); máy cũ: material hệ thống;
  /// - tối: lót mặt xám than dưới kính để thẻ nổi khỏi nền gần đen;
  /// - viền sáng mảnh (sáng ở trên, tắt dần xuống), bóng mềm có độ lệch;
  /// - Reduce Transparency: mặt thẻ đặc, viền token.
  public func dsCard(radius: CGFloat = DS.Radius.xl) -> some View {
    modifier(DSCardSurface(radius: radius))
  }
}

public struct DSCardSurface: ViewModifier {
  let radius: CGFloat
  @Environment(\.accessibilityReduceTransparency) private var reduceTransparency
  @Environment(\.colorScheme) private var scheme

  public init(radius: CGFloat = DS.Radius.xl) { self.radius = radius }

  public func body(content: Content) -> some View {
    let shape = RoundedRectangle(cornerRadius: radius, style: .continuous)
    content
      .modifier(DSGlassSurface(shape: shape, solid: reduceTransparency))
      .background {
        if scheme == .dark { shape.fill(DS.Color.secondary.swiftUI) }
      }
      // Bóng chỉ từ HÌNH thẻ, không từ nội dung (05/12, "tụt fps"): `.shadow` đặt trên cả thẻ kính
      // bắt GPU dựng lại cả thẻ ngoài màn hình mỗi khung khi cuộn. Xem `DSOuterShadow`.
      .background { DSOuterShadow(shape: shape, color: .black.opacity(scheme == .dark ? 0.3 : 0.07), radius: 18, y: 8) }
      .overlay {
        shape.strokeBorder(
          reduceTransparency
            ? AnyShapeStyle(DS.Color.border.swiftUI)
            : AnyShapeStyle(
              LinearGradient(
                colors: [.white.opacity(scheme == .dark ? 0.26 : 0.7), .white.opacity(scheme == .dark ? 0.08 : 0.15)],
                startPoint: .top, endPoint: .bottom)),
          lineWidth: 0.75)
      }
  }
}

/// Soft drop shadow cast by a shape alone, cut away inside the shape so it can sit behind glass
/// or any surface without tinting it. Use it in `.background` instead of `.shadow` on a whole
/// card: a shadow on arbitrary content (text, images, glass) makes the GPU re-render that content
/// off-screen on every frame while it scrolls; the shadow of a plain shape is drawn once.
///
/// Bóng của riêng một hình, khoét bỏ phần trong hình — đặt sau kính hay nền đặc đều không đổi
/// màu mặt thẻ. Thay `.shadow` trên cả thẻ (05/12, Kiệt: "tụt fps").
public struct DSOuterShadow<S: Shape>: View {
  let shape: S
  let color: Color
  let radius: CGFloat
  let x: CGFloat
  let y: CGFloat

  public init(shape: S, color: Color, radius: CGFloat, x: CGFloat = 0, y: CGFloat = 0) {
    self.shape = shape
    self.color = color
    self.radius = radius
    self.x = x
    self.y = y
  }

  public var body: some View {
    ZStack {
      shape.fill(Color.black).shadow(color: color, radius: radius, x: x, y: y)
      shape.fill(Color.black).blendMode(.destinationOut)
    }
    .compositingGroup()
    .allowsHitTesting(false)
    .accessibilityHidden(true)
  }
}

/// Mặt kính dùng chung của DS (thẻ, hàng lối tắt).
public struct DSGlassSurface<S: Shape>: ViewModifier {
  let shape: S
  let solid: Bool

  public init(shape: S, solid: Bool) {
    self.shape = shape
    self.solid = solid
  }

  public func body(content: Content) -> some View {
    if solid {
      content.background(DS.Color.card.swiftUI, in: shape)
    } else {
      // Cards use the system material, not Liquid Glass (`glassEffect`), on every iOS version.
      // Measured on iPhone 16 Pro Max (11/12, scroll-deceleration hitches, 3 flings): Nutrition page
      // with glass cards 2–5 hitches / 8–16 ms/s; with material 0; one GlassEffectContainer around
      // the page did not help. Small interactive controls (Performance switcher, composer) keep glass.
      //
      // Thẻ dùng material hệ thống thay Liquid Glass (Kiệt 11/12: "cả app"): đo trên iPhone, trang
      // Dinh dưỡng với thẻ kính giật 2–5 lần mỗi lượt cuộn trôi, material thì 0.
      content.background(.regularMaterial, in: shape)
    }
  }
}

#Preview("Light") {
  DSCard {
    VStack(alignment: .leading, spacing: DS.Spacing.sm) {
      Text("Buổi tập hôm nay").font(DS.TextStyle.headline)
      Text("3 bài · 45 phút").font(DS.TextStyle.body).foregroundStyle(DS.Color.mutedForeground.swiftUI)
    }
  }
  .padding()
  .preferredColorScheme(.light)
}

#Preview("Dark") {
  DSCard {
    VStack(alignment: .leading, spacing: DS.Spacing.sm) {
      Text("Buổi tập hôm nay").font(DS.TextStyle.headline)
      Text("3 bài · 45 phút").font(DS.TextStyle.body).foregroundStyle(DS.Color.mutedForeground.swiftUI)
    }
  }
  .padding()
  .preferredColorScheme(.dark)
}

#Preview("Dynamic Type XXL") {
  DSCard {
    VStack(alignment: .leading, spacing: DS.Spacing.sm) {
      Text("Buổi tập hôm nay").font(DS.TextStyle.headline)
      Text("3 bài · 45 phút").font(DS.TextStyle.body).foregroundStyle(DS.Color.mutedForeground.swiftUI)
    }
  }
  .padding()
  .dynamicTypeSize(.accessibility3)
}
#endif
