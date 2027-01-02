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
  /// An icon in the navigation bar. On iOS 26 the system draws its glass circle at 44 pt by itself; a fixed frame made
  /// it an oval next to the round back button. Older systems still need the frame for a full touch target.
  ///
  /// Biểu tượng trên thanh điều hướng: iOS 26 tự vẽ nút kính tròn 44 pt, tự đặt khung thì nút thành bầu dục cạnh nút
  /// Quay lại hình tròn. Bản iOS cũ vẫn cần khung để đủ vùng chạm.
  @ViewBuilder func barIcon() -> some View {
    if #available(iOS 26, *) { self } else { frame(minWidth: 44, minHeight: 44) }
  }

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

  /// The same background for a bar pinned to the TOP of a scrolling page (search field, filter chips): the page colour
  /// with a short fade below it, so rows scrolling underneath never show through the controls.
  ///
  /// Nền cho thanh ghim trên đầu trang cuộn (ô tìm, chip lọc): màu trang, mép dưới tan dần, để hàng cuộn bên dưới
  /// không hiện xuyên qua (Kiệt 02/01: ô tìm và chip đè lên danh sách).
  func ascndTopBar() -> some View {
    background {
      VStack(spacing: 0) {
        DS.Color.background.swiftUI
        LinearGradient(
          colors: [DS.Color.background.swiftUI, DS.Color.background.swiftUI.opacity(0)], startPoint: .top,
          endPoint: .bottom
        )
        .frame(height: 16)
      }
      .padding(.bottom, -16)
      .ignoresSafeArea(edges: .top)
      .allowsHitTesting(false)
    }
  }

  /// The save button of a form, pinned to the bottom of the sheet with an optional line above it saying why it cannot
  /// save. Pinned means it is always within reach, also above the keyboard.
  ///
  /// Nút lưu của biểu mẫu: ghim ở đáy, cùng chỗ trong mọi tấm ghi số liệu (23/12: có tấm ghim, có tấm để trôi giữa trang).
  func formBar(error: String? = nil, @ViewBuilder button: () -> some View) -> some View {
    let button = button()
    return safeAreaInset(edge: .bottom, spacing: 0) {
      VStack(spacing: DS.Spacing.xs) {
        if let error {
          Text(verbatim: error)
            .font(DS.TextStyle.footnote)
            .foregroundStyle(DS.Color.destructive.swiftUI)
            .multilineTextAlignment(.center)
        }
        button
      }
      .padding(.horizontal, DS.Spacing.md)
      .padding(.top, DS.Spacing.sm)
      .barBottomRoom()
      .ascndBottomBar()
    }
  }
}
