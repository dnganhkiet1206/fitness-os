import ASCNDDesignSystem
import SwiftUI

/// A row that becomes a column at the accessibility text sizes, so a name and its number stop fighting for one line.
///
/// Một hàng; khi chữ rất lớn thì xếp dọc, để tên và số không còn giành nhau một dòng.
struct AdaptiveRow<Content: View>: View {
  var alignment: VerticalAlignment = .center
  var spacing: CGFloat = 8
  /// Khoảng cách khi xếp dọc.
  var stackedSpacing: CGFloat = 4
  @ViewBuilder let content: Content
  @Environment(\.dynamicTypeSize) private var size

  var body: some View {
    let layout = size.isAccessibilitySize
      ? AnyLayout(VStackLayout(alignment: .leading, spacing: stackedSpacing))
      : AnyLayout(HStackLayout(alignment: alignment, spacing: spacing))
    layout { content }
  }
}

extension View {
  /// One background for every pinned bottom bar: the page colour with a short fade above it. The system material turns
  /// into a grey slab on the dark page.
  ///
  /// Một nền cho mọi thanh nút ghim dưới đáy: màu trang, mép trên tan dần. Lớp vật liệu của hệ thống
  /// thành mảng xám trên nền tối.
  func ascndBottomBar() -> some View {
    background {
      VStack(spacing: 0) {
        LinearGradient(
          colors: [DS.Color.background.swiftUI.opacity(0), DS.Color.background.swiftUI], startPoint: .top,
          endPoint: .bottom
        )
        .frame(height: 16)
        DS.Color.background.swiftUI
      }
      .padding(.top, -16)
      .ignoresSafeArea(edges: .bottom)
      .allowsHitTesting(false)
    }
  }
}
