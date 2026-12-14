import ASCNDCore
import SwiftUI

/// "Số này sai?" (Lát 2, mock ⑤ đã duyệt 13/12): nhấn giữ một thẻ chỉ số → mục "Number looks wrong?" →
/// form góp ý một ô, loại "Số sai", gắn sẵn tên chỉ số + số đang hiện + ảnh màn hình.
///
/// Chỉ hiện khi đã đăng nhập. Form mở sau khi menu đóng hẳn (0,4 giây) để ảnh chụp là màn của
/// người dùng, không phải menu. VoiceOver thấy mục này trong "Tác vụ" của thẻ.
private struct WrongNumberMenu: ViewModifier {
  let metric: () -> Feedback.Metric?
  @Environment(AppServices.self) private var services: AppServices?

  func body(content: Content) -> some View {
    if let services, services.session.session != nil {
      content.contextMenu {
        if let m = metric() {
          Button {
            Task { @MainActor in
              try? await Task.sleep(for: .milliseconds(400))
              services.feedback.open(services: services, screenshot: true, metric: m)
            }
          } label: {
            Label(String(localized: "feedback.wrongnumber"), systemImage: "flag")
          }
          .accessibilityIdentifier("feedback.wrongnumber")
        }
      }
    } else {
      content
    }
  }
}

extension View {
  /// Thêm "Số này sai?" vào menu nhấn giữ. `metric` nil = chưa có số để báo (đang tải, chưa chấm).
  func wrongNumberMenu(_ metric: @escaping () -> Feedback.Metric?) -> some View {
    modifier(WrongNumberMenu(metric: metric))
  }
}
