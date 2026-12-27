import ASCNDDesignSystem
import SwiftUI

/// The one close / cancel control for sheets and full-screen viewers that have no navigation bar:
/// a glass text capsule, 40pt tall with a 44pt touch target, placed at the top leading corner.
/// Screens with a navigation bar use a plain text toolbar button instead, which the system draws the same way.
///
/// Một kiểu nút đóng cho toàn app (Kiệt duyệt mock 27/12): chip chữ "Đóng" (chỉ xem) hay "Huỷ"
/// (đang nhập / xác nhận) ở góc trên bên trái; không còn nút tròn ✕. Sheet có thanh điều hướng thì dùng
/// nút chữ trên thanh.
struct SheetChip: View {
  let title: String
  let action: () -> Void
  @Environment(\.accessibilityReduceTransparency) private var reduceTransparency

  var body: some View {
    Button(action: action) {
      label
        .frame(minHeight: 44)
        .contentShape(Rectangle())
    }
    .buttonStyle(TodayPressStyle(scale: 0.96))
  }

  @ViewBuilder private var label: some View {
    let text = Text(verbatim: title)
      .font(DS.TextStyle.body.weight(.medium))
      .foregroundStyle(DS.Color.foreground.swiftUI)
      .lineLimit(1)
      .padding(.horizontal, 16)
      .frame(minHeight: 40)
    if reduceTransparency {
      text.background(DS.Color.card.swiftUI, in: Capsule())
    } else if #available(iOS 26.0, *) {
      text.glassEffect(.regular.interactive(), in: .capsule)
    } else {
      text.background(.regularMaterial, in: Capsule())
    }
  }
}
