import ASCNDDesignSystem
import SwiftUI

/// Tiêu đề một phần của trang ("Hôm nay của bạn", "Kết quả", "Thư viện"), thẳng với tiêu đề lớn của trang
/// (thụt 4 điểm so với mép thẻ), chữ phụ hay nút ở bên phải.
/// 23/12: trước đó mỗi trang tự viết: cỡ 20 hoặc 22, chỗ thụt chỗ không.
struct SectionHeading<Trailing: View>: View {
  private let title: String
  private let trailing: Trailing

  init(_ title: String, @ViewBuilder trailing: () -> Trailing) {
    self.title = title
    self.trailing = trailing()
  }

  @Environment(\.dynamicTypeSize) private var typeSize

  var body: some View {
    // chữ rất lớn: chữ phụ xuống dòng dưới, không ép tên nhóm gãy từng chữ
    let big = typeSize.isAccessibilitySize
    let layout = big
      ? AnyLayout(VStackLayout(alignment: .leading, spacing: DS.Spacing.xs))
      : AnyLayout(HStackLayout(alignment: .firstTextBaseline, spacing: DS.Spacing.sm))
    layout {
      Text(verbatim: title)
        .font(DS.TextStyle.title)
        .foregroundStyle(DS.Color.foreground.swiftUI)
        .fixedSize(horizontal: false, vertical: true)
        .accessibilityAddTraits(.isHeader)
      if !big { Spacer(minLength: 0) }
      trailing
        .font(DS.TextStyle.footnote)
        .foregroundStyle(DS.Color.mutedForeground.swiftUI)
    }
    .frame(maxWidth: .infinity, alignment: .leading)
    .padding(.horizontal, 4)
  }
}

extension SectionHeading where Trailing == EmptyView {
  init(_ title: String) { self.init(title) { EmptyView() } }
}

/// Chữ của nút "Xem tất cả" cạnh `SectionHeading`: một màu, luôn có mũi tên, vùng chạm 44 điểm.
struct SeeAllLabel: View {
  var body: some View {
    HStack(spacing: 2) {
      Text("workoutshome.seeall")
      Image(systemName: "chevron.right").font(.caption.weight(.semibold)).accessibilityHidden(true)
    }
    .font(DS.TextStyle.footnote.weight(.semibold))
    .foregroundStyle(DS.Color.foreground.swiftUI)
    .frame(minHeight: 44)
    .contentShape(Rectangle())
  }
}

extension View {
  /// The name of a group or list on a sheet, or of a list inside a card. `eyebrow` is only for the small line that
  /// introduces a large number or sentence right below it.
  ///
  /// Tên một nhóm trên tấm, hay tên một danh sách trong thẻ (23/12: trước đó nơi chữ hoa nhỏ, nơi chữ đậm).
  func groupTitle() -> some View {
    font(DS.TextStyle.headline)
      .foregroundStyle(DS.Color.foreground.swiftUI)
      .accessibilityAddTraits(.isHeader)
  }
}

extension View {
  /// Nhãn nhỏ viết hoa trên đầu thẻ hay đầu một nhóm hàng: một cỡ, một độ giãn chữ ở mọi nơi.
  func eyebrow(_ color: Color = DS.Color.mutedForeground.swiftUI) -> some View {
    font(DS.TextStyle.caption.weight(.semibold))
      .textCase(.uppercase)
      .tracking(0.8)
      .foregroundStyle(color)
  }
}
