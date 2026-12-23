import ASCNDDesignSystem
import SwiftUI

/// The hairline between two rows of a card. It starts where the row's words start and stops at the same margin on the
/// right, exactly like the separators of the system lists in the app. `leading` is where the words start.
///
/// Đường kẻ giữa hai hàng trong thẻ (23/12: trước hơn bốn mươi chỗ tự vẽ, chạy tới sát mép phải và đậm nhạt khác nhau,
/// trong khi danh sách của hệ thống dừng trước mép).
struct RowDivider: View {
  var leading: CGFloat = DS.Spacing.md

  init(_ leading: CGFloat = DS.Spacing.md) { self.leading = leading }

  var body: some View {
    Divider()
      .opacity(0.6)
      .padding(.leading, leading)
      .padding(.trailing, DS.Spacing.md)
  }
}
