import ASCNDDesignSystem
import SwiftUI

/// The one pill for picking among a few short choices or filtering a list: filled with the colour of its area when on,
/// a flat card with a hairline when off. The weight of the text stays the same in both states, so the row does not
/// shift when the choice changes, and there is no blur behind it, which keeps long rows of chips smooth to scroll.
///
/// Chip chọn / chip lọc dùng chung cả app (23/12: trước đó mười nơi tự vẽ, cao 34, 36, 40 lẫn lộn, có nơi chữ đổi độ
/// đậm nên cả hàng xê dịch khi chọn). Đang chọn: nền màu của nhóm; chưa chọn: nền thẻ và viền mảnh. `fills` là chip giãn
/// đều hết bề ngang hàng, cao 44.
struct ChoiceChip: View {
  let title: String
  var symbol: String? = nil
  let on: Bool
  let tint: Color
  /// Màu chữ khi đang chọn. Chỉ đổi khi `tint` là màu nền sáng (nút trắng ở nền tối).
  var ink: Color = .white
  var fills = false
  let action: () -> Void

  var body: some View {
    Button(action: action) {
      Label {
        Text(verbatim: title)
      } icon: {
        if let symbol { Image(systemName: symbol).imageScale(.small) }
      }
      .labelStyle(ChipLabelStyle())
      .choiceChip(on: on, tint: tint, ink: ink, fills: fills)
    }
    .buttonStyle(TodayPressStyle(scale: 0.97))
    .accessibilityAddTraits(on ? .isSelected : [])
  }
}

extension View {
  /// Mặt của chip chọn, cho nơi nhãn không chỉ là chữ (xem `ChoiceChip`).
  func choiceChip(on: Bool, tint: Color, ink: Color = .white, fills: Bool = false) -> some View {
    font(DS.TextStyle.footnote.weight(.semibold))
      .lineLimit(1)
      .minimumScaleFactor(fills ? 0.75 : 1)
      .foregroundStyle(on ? ink : DS.Color.foreground.swiftUI)
      // giãn đều: bốn chip một hàng trên máy hẹp nhất cần từng điểm ("15–30 phút")
      .padding(.horizontal, fills ? DS.Spacing.xs : 14)
      .frame(maxWidth: fills ? .infinity : nil, minHeight: fills ? 44 : 36)
      .background(on ? tint : DS.Color.card.swiftUI, in: Capsule())
      .overlay(Capsule().strokeBorder(on ? Color.clear : DS.Color.border.swiftUI, lineWidth: 1))
      .frame(minHeight: 44)
      .contentShape(Rectangle())
  }
}
