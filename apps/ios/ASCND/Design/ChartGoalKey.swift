import ASCNDDesignSystem
import SwiftUI

/// Chú thích đường mục tiêu của một biểu đồ: đoạn nét đứt mẫu + "Mục tiêu 10.000".
///
/// Đặt ở đầu thẻ, không trên biểu đồ: nhãn treo trên đường mục tiêu bị cột cao hơn mục
/// tiêu che mất (29/10, Hồi phục: "Mục tiêu 60" nằm đè cột Thứ 4). `value` đã định dạng
/// sẵn kèm đơn vị ("8h", "130 g").
struct ChartGoalKey: View {
  let value: String
  var tint: Color = DS.Color.mutedForeground.swiftUI

  var body: some View {
    HStack(spacing: 4) {
      Path { p in
        p.move(to: .init(x: 0, y: 1))
        p.addLine(to: .init(x: 14, y: 1))
      }
      .stroke(tint, style: StrokeStyle(lineWidth: 1.5, dash: [3, 2]))
      .frame(width: 14, height: 2)
      Text(String(localized: "chart.goal \(value)"))
        .foregroundStyle(DS.Color.mutedForeground.swiftUI)
    }
    .font(DS.TextStyle.caption.monospacedDigit())
    .accessibilityElement(children: .combine)
  }
}

/// Hàng đầu thẻ biểu đồ: tiêu đề bên trái, chú thích mục tiêu bên phải; không vừa một
/// hàng (cỡ chữ trợ năng) thì xếp dọc thay vì ép hai cột hẹp.
struct ChartHeader<Title: View>: View {
  let goal: ChartGoalKey?
  @ViewBuilder var title: () -> Title

  var body: some View {
    ViewThatFits(in: .horizontal) {
      HStack(alignment: .firstTextBaseline) {
        title()
        Spacer(minLength: DS.Spacing.sm)
        goal
      }
      VStack(alignment: .leading, spacing: 4) {
        title()
        goal
      }
    }
  }
}

/// One colour rule for every goal mark in the app: a day, bar or ring that has not reached its
/// goal is drawn in the pale tint, a reached one in the full tint, and a day with no data in grey.
///
/// Quy ước chung (Kiệt 04/12: "chưa đạt mục tiêu thì chưa sáng, tất cả phải như vậy"). Trước đó
/// mỗi nơi một kiểu: Vận động nhạt 0.45, Dinh dưỡng 0.35, Giấc ngủ và Tổng kết tuần luôn đậm,
/// vòng Kết quả luôn đậm kể cả khi "Cần chú ý". Biểu đồ không có mục tiêu (nhịp tim, sẵn sàng —
/// đường ngang là trung bình) không theo quy ước này.
enum GoalStyle {
  /// Độ đậm của phần chưa đạt.
  static let below = 0.4

  static func tint(_ color: Color, reached: Bool) -> Color { reached ? color : color.opacity(below) }

  /// Khoảng hở giữa đầu cột và con số trên nó. Cột gần tới mục tiêu thì số nằm đúng chỗ đường mục tiêu và bị gạch
  /// ngang (22/12: "7h15", "7h00" ở Giấc ngủ); khi ấy nhấc số lên trên đường.
  /// - Parameters:
  ///   - domainTop: giá trị ở đỉnh trục đứng; `height`: chiều cao cả biểu đồ, tính cả hàng tên ngày.
  static func labelSpacing(_ value: Double, goal: Double, domainTop: Double, height: CGFloat) -> CGFloat {
    guard domainTop > 0 else { return 2 }
    let gap = (goal - value) / domainTop * Double(height - 22)
    return gap > 0 && gap < 15 ? gap + 2 : 2
  }

  /// Màu ngày chưa ghi.
  static var missing: Color { DS.Color.mutedForeground.swiftUI.opacity(0.35) }

  /// kcal một ngày "đạt" khi trong ±10% mục tiêu — cùng cách đếm ngày đạt của `MetricAnalysis`.
  static func kcalReached(_ v: Double, target: Double) -> Bool {
    target > 0 && v >= target * 0.9 && v <= target * 1.1
  }
}
