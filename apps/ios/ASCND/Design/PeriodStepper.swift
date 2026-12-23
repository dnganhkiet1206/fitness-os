import ASCNDDesignSystem
import SwiftUI

/// The one control that moves a page back and forward by a day or a week: an arrow on each side, the name of the period
/// in the middle, and under it either the exact dates or a way back to the current period.
///
/// Thanh lùi/tới một ngày hay một tuần, dùng chung cho Nhật ký bữa ăn, Kế hoạch tuần và Tổng kết tuần (23/12: trước ba
/// trang vẽ ba kiểu).
struct PeriodStepper: View {
  struct Arrow {
    let label: String
    let enabled: Bool
    let action: () -> Void
  }

  /// Đường quay về kỳ hiện tại; chỉ truyền khi đang xem kỳ khác.
  struct Reset {
    let title: String
    let tint: Color
    let action: () -> Void
  }

  let title: String
  /// Ngày tháng cụ thể, khi tên kỳ là "Hôm nay" / "Tuần này".
  var detail: String?
  var reset: Reset?
  let back: Arrow
  let forward: Arrow

  var body: some View {
    HStack(spacing: DS.Spacing.sm) {
      button("chevron.left", back)
      VStack(spacing: 1) {
        Text(verbatim: title)
          .font(DS.TextStyle.headline.monospacedDigit())
          .multilineTextAlignment(.center)
          .accessibilityAddTraits(.isHeader)
        if let detail {
          Text(verbatim: detail)
            .font(DS.TextStyle.footnote.monospacedDigit())
            .foregroundStyle(DS.Color.mutedForeground.swiftUI)
            .multilineTextAlignment(.center)
        }
        if let reset {
          Button(action: reset.action) {
            Text(verbatim: reset.title)
              .font(DS.TextStyle.footnote.weight(.semibold))
              .foregroundStyle(reset.tint)
          }
          .buttonStyle(TapTargetStyle())
          // Vùng chạm 44 pt nhưng hàng không cao thêm.
          .padding(.vertical, -11)
        }
      }
      .frame(maxWidth: .infinity)
      // Không gộp: nút quay về bên trong phải bấm được bằng VoiceOver.
      button("chevron.right", forward)
    }
    .dsHaptic(.selection, trigger: title)
  }

  private func button(_ icon: String, _ arrow: Arrow) -> some View {
    Button(action: arrow.action) {
      Image(systemName: icon)
        .font(.body.weight(.semibold))
        .foregroundStyle(DS.Color.foreground.swiftUI)
        .frame(width: 44, height: 44)
        .background(Circle().fill(DS.Color.foreground.swiftUI.opacity(0.05)))
        .contentShape(Circle())
    }
    .buttonStyle(TodayPressStyle())
    .disabled(!arrow.enabled)
    .opacity(arrow.enabled ? 1 : 0.35)
    .accessibilityLabel(Text(verbatim: arrow.label))
  }
}
