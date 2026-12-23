import ASCNDDesignSystem
import SwiftUI

/// The app's list. The system's grouped list has its own white, margins and gaps, so a list page looked like it came
/// from another app next to a page of cards. Rows here are the colour of `dsCard`, on the same margins.
///
/// Danh sách của app (23/12): hàng cùng màu với thẻ `dsCard`, lề 16 như trang thẻ, khoảng giữa các nhóm bằng khoảng
/// giữa các thẻ. Hàng tự đặt `listRowBackground` thì giữ của nó.
struct PaperList<Content: View>: View {
  @ViewBuilder let content: Content

  var body: some View {
    List { content.listRowBackground(PaperRow.fill) }.modifier(PaperListLayout())
  }
}

/// Same surface for a `Form` (text fields, pickers and switches in rows).
///
/// Cùng bề mặt cho biểu mẫu `Form`.
struct PaperForm<Content: View>: View {
  @ViewBuilder let content: Content

  var body: some View {
    Form { content.listRowBackground(PaperRow.fill) }.modifier(PaperListLayout())
  }
}

enum PaperRow {
  /// Tối: đúng màu mặt kính của `dsCard` đo trên ảnh chụp (41/41/42). Sáng: thẻ đo được 246/245/242 nhưng có bóng và
  /// viền để tách khỏi nền; hàng danh sách không có, nên sáng hơn thẻ một chút cho khỏi chìm ở nửa dưới trang.
  static let fill = Color(uiColor: UIColor { $0.userInterfaceStyle == .dark
    ? UIColor(red: 41 / 255, green: 41 / 255, blue: 42 / 255, alpha: 1)
    : UIColor(red: 253 / 255, green: 252 / 255, blue: 250 / 255, alpha: 1) })
}

private struct PaperListLayout: ViewModifier {
  @ScaledMetric(relativeTo: .body) private var column: CGFloat = 680
  @State private var width: CGFloat = 0

  func body(content: Content) -> some View {
    content
      .listStyle(.insetGrouped)
      .listSectionSpacing(DS.Spacing.md)
      // màn rộng: một cột ở giữa, như `readableColumn`
      .contentMargins(.horizontal, max(DS.Spacing.md, ((width - column) / 2).rounded(.down)), for: .scrollContent)
      .contentMargins(.top, DS.Spacing.md, for: .scrollContent)
      .onGeometryChange(for: CGFloat.self) { $0.size.width > 600 ? $0.size.width : 0 } action: { width = $0 }
  }
}
