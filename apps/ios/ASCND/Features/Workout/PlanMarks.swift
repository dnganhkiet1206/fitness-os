import ASCNDCore
import ASCNDDesignSystem
import SwiftUI

/// Dấu trạng thái của một ngày trong kế hoạch — TRANG TRÍ, không bấm (ô ngày
/// bọc nó mới là vùng chạm). Dùng chung cho dải ngày và chú giải của Kế hoạch
/// tuần, cùng bộ dấu với dải tuần ở trang gốc Tập luyện.
struct PlanDayMark: View {
  let status: DayStatus
  /// Màu nhấn (vòng / dấu tích).
  let tint: Color
  /// Màu của lá (nghỉ) và chấm (chưa lên lịch).
  let muted: Color
  /// Đường kính vòng; chấm "chưa lên lịch" bằng một nửa.
  var size: CGFloat = 11

  var body: some View {
    Group {
      switch status {
      case .done:
        Image(systemName: "checkmark.circle.fill").font(.system(size: size + 2)).foregroundStyle(tint)
      case .todo:
        Circle().strokeBorder(tint, lineWidth: 1.5).frame(width: size, height: size)
      case .missed:
        Circle().strokeBorder(tint.opacity(0.5), style: StrokeStyle(lineWidth: 1.2, dash: [2, 2]))
          .frame(width: size, height: size)
      case .rest:
        Image(systemName: "leaf").font(.system(size: size - 1)).foregroundStyle(muted)
      case .unplanned:
        Circle().fill(muted.opacity(0.2)).frame(width: size / 2, height: size / 2)
      }
    }
    .accessibilityHidden(true)
  }
}

/// Icon tròn có nền nhạt trước tên một buổi — trang trí, không bấm.
struct PlanIconBadge: View {
  let symbol: String
  let tint: Color
  var size: CGFloat = 36

  var body: some View {
    Image(systemName: symbol)
      .font(.footnote)
      .foregroundStyle(tint)
      .frame(width: size, height: size)
      .background(tint.opacity(0.12), in: Circle())
      .accessibilityHidden(true)
  }
}

/// Chú giải bộ dấu của dải tuần, dùng chung cho Tập luyện và Dinh dưỡng (Kiệt 04/12: "thêm chú thích
/// bên mục dinh dưỡng tương tự như bên tập luyện"). Một hàng khi vừa; chữ to (cỡ trợ năng) thì lưới hai
/// cột — ép một hàng thì hàng rộng hơn màn hình và kéo cả trang tràn ngang (soát AX3 20/11).
struct WeekMarkLegend: View {
  /// Các mục theo thứ tự hiện: dấu + chữ đã bản địa hoá.
  let items: [(mark: WeekDay.Mark, label: String)]
  let tint: Color

  var body: some View {
    ViewThatFits(in: .horizontal) {
      HStack(spacing: 10) {
        ForEach(items.indices, id: \.self) { item(items[$0]) }
      }
      .lineLimit(1)
      .minimumScaleFactor(0.8)
      Grid(alignment: .leading, horizontalSpacing: 16, verticalSpacing: 4) {
        ForEach(Array(stride(from: 0, to: items.count, by: 2)), id: \.self) { i in
          GridRow {
            item(items[i])
            if i + 1 < items.count { item(items[i + 1]) }
          }
        }
      }
    }
    .font(DS.TextStyle.caption)
    .foregroundStyle(DS.Color.mutedForeground.swiftUI)
    .frame(maxWidth: .infinity)
    .padding(.bottom, DS.Spacing.xs)
    .accessibilityHidden(true)
  }

  /// Một mục — đúng dấu và cỡ của chú giải ở Kế hoạch tuần (Kiệt 28/11: "giống nhau").
  private func item(_ it: (mark: WeekDay.Mark, label: String)) -> some View {
    HStack(spacing: 4) {
      PlanDayMark(status: Self.status(it.mark), tint: tint, muted: DS.Color.mutedForeground.swiftUI, size: 9)
      Text(verbatim: it.label)
    }
  }

  static func status(_ m: WeekDay.Mark) -> DayStatus {
    switch m {
    case .done: .done
    case .planned: .todo
    case .missed: .missed
    case .rest: .rest
    case .none: .unplanned
    }
  }
}
