import ASCNDDesignSystem
import SwiftUI

/// Two to four small numbers of equal weight in one quiet strip inside a card, separated by hairlines.
///
/// Dải số phụ trong thẻ: hai tới bốn số ngang hàng, chia cột đều, ngăn bằng vạch mảnh (23/12: trang buổi tập và trang
/// hiệu chỉnh mục tiêu trước đây mỗi nơi vẽ một kiểu).
struct StatStrip: View {
  struct Item: Identifiable {
    let value: String
    let label: String
    var tint: Color = DS.Color.foreground.swiftUI
    /// Lời đọc khi nhãn hiện ra bị rút gọn ("~7 phút (ước lượng)").
    var spoken: String? = nil
    var id: String { label }
  }

  let items: [Item]

  var body: some View {
    HStack(spacing: 0) {
      ForEach(Array(items.enumerated()), id: \.element.id) { i, item in
        if i > 0 {
          Rectangle()
            .fill(DS.Color.mutedForeground.swiftUI.opacity(0.25))
            .frame(width: 1, height: 28)
            .accessibilityHidden(true)
        }
        VStack(spacing: 2) {
          Text(verbatim: item.value)
            .font(DS.TextStyle.title2.monospacedDigit())
            .foregroundStyle(item.tint)
            .lineLimit(1)
            .minimumScaleFactor(0.7)
          Text(verbatim: item.label)
            .font(DS.TextStyle.caption)
            .foregroundStyle(DS.Color.mutedForeground.swiftUI)
            .lineLimit(2)
            .multilineTextAlignment(.center)
            .minimumScaleFactor(0.8)
        }
        .padding(.horizontal, 4)
        .frame(maxWidth: .infinity)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(Text(verbatim: "\(item.value) \(item.spoken ?? item.label)"))
      }
    }
    .padding(.vertical, DS.Spacing.sm)
    .background(
      DS.Color.secondary.swiftUI.opacity(0.6), in: RoundedRectangle(cornerRadius: DS.Radius.md, style: .continuous))
  }
}
